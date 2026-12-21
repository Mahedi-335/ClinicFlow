import { z } from "zod";

/**
 * Phase 5 schemas: appointments and live queue.
 * Appointment times are UTC ISO strings on the wire; availability
 * slots are computed in facility-local wall time and converted to
 * UTC by the API. `reasonDetail` is a restricted clinical field:
 * only principals with `encounters.read` ever receive it.
 */

const uuid = z.string().uuid();
const dateOnly = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, "date must be YYYY-MM-DD")
  .refine((value) => !Number.isNaN(Date.parse(`${value}T00:00:00Z`)), "invalid date");
const isoDateTime = z
  .string()
  .trim()
  .refine((value) => !Number.isNaN(Date.parse(value)), "must be an ISO date-time");
const optionalText = (max: number) => z.string().trim().max(max).nullable().optional();

export const APPOINTMENT_STATUSES = [
  "requested",
  "confirmed",
  "checked_in",
  "in_progress",
  "completed",
  "cancelled",
  "no_show",
] as const;
export type AppointmentStatus = (typeof APPOINTMENT_STATUSES)[number];

export const QUEUE_ENTRY_STATUSES = [
  "waiting",
  "called",
  "serving",
  "skipped",
  "completed",
  "cancelled",
] as const;
export type QueueEntryStatus = (typeof QUEUE_ENTRY_STATUSES)[number];

export const APPOINTMENT_SOURCES = ["booked", "walk_in", "phone", "online_request"] as const;

export const REASON_CATEGORIES = [
  "consultation",
  "follow_up",
  "review",
  "procedure",
  "diagnostic",
  "other",
] as const;

/** Reminder offsets in minutes before start (max 5, up to 30 days).
 *  An empty array means no reminders; omitted means the default. */
export const reminderOffsetsMinutesSchema = z
  .array(
    z
      .number()
      .int()
      .min(0)
      .max(60 * 24 * 30),
  )
  .max(5)
  .optional();

export const appointmentCreateSchema = z
  .object({
    patientId: uuid,
    practitionerId: uuid,
    facilityId: uuid,
    departmentId: uuid.nullable().optional(),
    roomId: uuid.nullable().optional(),
    startsAt: isoDateTime,
    endsAt: isoDateTime,
    source: z.enum(APPOINTMENT_SOURCES).default("booked"),
    reasonCategory: z.enum(REASON_CATEGORIES).default("consultation"),
    /** Restricted: stored, but only returned with encounters.read. */
    reasonDetail: optionalText(1000),
    status: z.enum(["requested", "confirmed"]).default("confirmed"),
    /** Higher = called earlier from the waiting queue. */
    priority: z.number().int().min(0).max(10).default(0),
    /** Book outside published availability (needs appointments.manage
     *  for the facility; always audited). Capacity still applies
     *  unless capacityOverride is also set. */
    availabilityOverride: z.boolean().default(false),
    capacityOverride: z.boolean().default(false),
    /** Reminder offsets in minutes before start. Defaults 24h + 2h. */
    reminderOffsetsMinutes: reminderOffsetsMinutesSchema,
    /** Retry-safe creation key (also accepted as Idempotency-Key header). */
    idempotencyKey: z.string().trim().min(8).max(128).optional(),
  })
  .refine((v) => Date.parse(v.endsAt) > Date.parse(v.startsAt), {
    message: "endsAt must be after startsAt",
  })
  .refine((v) => Date.parse(v.endsAt) - Date.parse(v.startsAt) <= 12 * 60 * 60 * 1000, {
    message: "appointment must be at most 12 hours",
  });
export type AppointmentCreateInput = z.infer<typeof appointmentCreateSchema>;

export const walkInCreateSchema = z.object({
  patientId: uuid,
  practitionerId: uuid,
  facilityId: uuid,
  departmentId: uuid.nullable().optional(),
  roomId: uuid.nullable().optional(),
  /** Defaults to now; must be facility-local today. */
  startsAt: isoDateTime.optional(),
  durationMinutes: z.number().int().min(5).max(240).default(15),
  reasonCategory: z.enum(REASON_CATEGORIES).default("consultation"),
  reasonDetail: optionalText(1000),
  priority: z.number().int().min(0).max(10).default(0),
  /** Walk-ins normally go straight into the queue. */
  checkInImmediately: z.boolean().default(true),
  capacityOverride: z.boolean().default(false),
  idempotencyKey: z.string().trim().min(8).max(128).optional(),
});
export type WalkInCreateInput = z.infer<typeof walkInCreateSchema>;

export const appointmentSlotsQuerySchema = z
  .object({
    practitionerId: uuid,
    facilityId: uuid,
    from: dateOnly,
    to: dateOnly,
  })
  .refine((v) => v.to >= v.from, { message: "to must be on/after from" })
  .refine(
    (v) => (Date.parse(`${v.to}T00:00:00Z`) - Date.parse(`${v.from}T00:00:00Z`)) / 86_400_000 <= 62,
    { message: "date range must be at most 62 days" },
  );
export type AppointmentSlotsQuery = z.infer<typeof appointmentSlotsQuerySchema>;

export const appointmentListQuerySchema = z.object({
  facilityId: uuid.optional(),
  practitionerId: uuid.optional(),
  patientId: uuid.optional(),
  status: z.enum(APPOINTMENT_STATUSES).optional(),
  /** Facility-local service date (needs facilityId for timezone;
   *  without it, matched against UTC date). */
  date: dateOnly.optional(),
  from: isoDateTime.optional(),
  to: isoDateTime.optional(),
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(200).default(50),
});
export type AppointmentListQuery = z.infer<typeof appointmentListQuerySchema>;

export const appointmentRescheduleSchema = z
  .object({
    startsAt: isoDateTime,
    endsAt: isoDateTime,
    reason: optionalText(240),
    availabilityOverride: z.boolean().default(false),
    capacityOverride: z.boolean().default(false),
    reminderOffsetsMinutes: reminderOffsetsMinutesSchema,
  })
  .refine((v) => Date.parse(v.endsAt) > Date.parse(v.startsAt), {
    message: "endsAt must be after startsAt",
  });
export type AppointmentRescheduleInput = z.infer<typeof appointmentRescheduleSchema>;

export const appointmentConfirmSchema = z.object({
  /** Reminder offsets scheduled on confirm. Defaults 24h + 2h. */
  reminderOffsetsMinutes: reminderOffsetsMinutesSchema,
});
export type AppointmentConfirmInput = z.infer<typeof appointmentConfirmSchema>;

export const appointmentCancelSchema = z.object({
  reason: optionalText(240),
});

export const appointmentTransitionSchema = z.object({
  note: optionalText(240),
});

export const queueListQuerySchema = z.object({
  facilityId: uuid,
  practitionerId: uuid.optional(),
  date: dateOnly.optional(),
});
export type QueueListQuery = z.infer<typeof queueListQuerySchema>;

export const noShowReportQuerySchema = z
  .object({
    facilityId: uuid.optional(),
    practitionerId: uuid.optional(),
    from: dateOnly,
    to: dateOnly,
  })
  .refine((v) => v.to >= v.from, { message: "to must be on/after from" });
export type NoShowReportQuery = z.infer<typeof noShowReportQuerySchema>;

/** Default reminder offsets: 24 hours and 2 hours before start. */
export const DEFAULT_REMINDER_OFFSETS_MINUTES = [24 * 60, 2 * 60] as const;
