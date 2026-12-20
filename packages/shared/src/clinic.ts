import { z } from "zod";

/**
 * Phase 4 schemas: patients, practitioners, scheduling setup.
 * Clinical sub-resources (allergies/conditions/history/documents)
 * are restricted fields: the API only returns them to principals
 * with `encounters.read` (doctor/nurse/medical director/owner).
 * Receptionist and billing roles keep registration basics only.
 */

const uuid = z.string().uuid();
const dateOnly = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, "date must be YYYY-MM-DD")
  .refine((value) => !Number.isNaN(Date.parse(`${value}T00:00:00Z`)), "invalid date");
const timeOnly = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$/, "time must be HH:MM");
const phone = z.string().trim().min(5).max(32);
const optionalText = (max: number) => z.string().trim().max(max).nullable().optional();

export const patientContactInputSchema = z.object({
  contactType: z.enum(["phone", "email", "address", "emergency", "other"]),
  value: z.string().trim().min(1).max(240),
  isPrimary: z.boolean().default(false),
});
export type PatientContactInput = z.infer<typeof patientContactInputSchema>;

export const patientIdentifierInputSchema = z.object({
  identifierType: z.string().trim().min(1).max(64),
  identifierValue: z.string().trim().min(1).max(128),
  issuingAuthority: optionalText(120),
});
export type PatientIdentifierInput = z.infer<typeof patientIdentifierInputSchema>;

export const patientCreateSchema = z.object({
  fullName: z.string().trim().min(2).max(200),
  dateOfBirth: dateOnly.nullable().optional(),
  sex: z.enum(["female", "male", "other", "unknown"]).nullable().optional(),
  bloodGroup: optionalText(8),
  phone: phone.nullable().optional(),
  email: z.string().trim().toLowerCase().email().max(254).nullable().optional(),
  addressLine: optionalText(240),
  city: optionalText(120),
  emergencyContactName: optionalText(160),
  emergencyContactPhone: phone.nullable().optional(),
  contacts: z.array(patientContactInputSchema).max(20).default([]),
  identifiers: z.array(patientIdentifierInputSchema).max(10).default([]),
  /** Must be true to proceed when duplicate candidates are found.
   *  The API never auto-merges; it warns and waits for this flag. */
  confirmDuplicate: z.boolean().default(false),
  /** Optional facility context for facility-scoped staff: the
   *  guard checks it against the caller's grant. The patient
   *  registry itself is organization-level, so this is not stored
   *  on the patient (registration audit records it). */
  facilityId: uuid.optional(),
});
export type PatientCreateInput = z.infer<typeof patientCreateSchema>;

export const patientUpdateSchema = z.object({
  fullName: z.string().trim().min(2).max(200).optional(),
  dateOfBirth: dateOnly.nullable().optional(),
  sex: z.enum(["female", "male", "other", "unknown"]).nullable().optional(),
  bloodGroup: optionalText(8),
  phone: phone.nullable().optional(),
  email: z.string().trim().toLowerCase().email().max(254).nullable().optional(),
  addressLine: optionalText(240),
  city: optionalText(120),
  emergencyContactName: optionalText(160),
  emergencyContactPhone: phone.nullable().optional(),
  /** Optimistic-lock version the client last read. Required. */
  version: z.number().int().min(1),
  /** Optional facility context for facility-scoped staff: the
   *  guard checks it against the caller's grant. The patient
   *  registry itself is organization-level, so this is not stored
   *  on the patient (registration audit records it). */
  facilityId: uuid.optional(),
});
export type PatientUpdateInput = z.infer<typeof patientUpdateSchema>;

export const patientSearchQuerySchema = z.object({
  /** Optional facility context for facility-scoped staff. */
  facilityId: uuid.optional(),
  query: z.string().trim().max(200).default(""),
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(100).default(20),
});
export type PatientSearchQuery = z.infer<typeof patientSearchQuerySchema>;

export const allergyInputSchema = z.object({
  substance: z.string().trim().min(1).max(200),
  reaction: optionalText(240),
  severity: z.enum(["mild", "moderate", "severe", "life_threatening"]).nullable().optional(),
});
export type AllergyInput = z.infer<typeof allergyInputSchema>;

export const conditionInputSchema = z.object({
  name: z.string().trim().min(1).max(200),
  code: optionalText(32),
  status: z.enum(["active", "resolved", "chronic", "suspected"]).default("active"),
  diagnosedOn: dateOnly.nullable().optional(),
  notes: optionalText(1000),
});
export type ConditionInput = z.infer<typeof conditionInputSchema>;

export const medicalHistoryInputSchema = z.object({
  category: z.enum(["surgery", "hospitalization", "family", "social", "medication", "other"]),
  title: z.string().trim().min(1).max(200),
  description: optionalText(2000),
  occurredOn: dateOnly.nullable().optional(),
});
export type MedicalHistoryInput = z.infer<typeof medicalHistoryInputSchema>;

/** Upload is base64 JSON (the Flutter client has no multipart need
 *  yet); size/type are validated again in the service. */
export const DOCUMENT_MIME_TYPES = [
  "application/pdf",
  "image/png",
  "image/jpeg",
  "image/webp",
] as const;
export const MAX_DOCUMENT_BYTES = 10 * 1024 * 1024;

export const patientDocumentUploadSchema = z.object({
  documentType: z.enum([
    "prescription",
    "lab_report",
    "imaging",
    "referral",
    "consent",
    "identity",
    "other",
  ]),
  title: z.string().trim().min(1).max(200),
  fileName: z.string().trim().min(1).max(200),
  mimeType: z.enum(DOCUMENT_MIME_TYPES),
  contentBase64: z
    .string()
    .min(1)
    .max(Math.ceil(MAX_DOCUMENT_BYTES * 1.4)),
  facilityId: uuid.nullable().optional(),
});
export type PatientDocumentUploadInput = z.infer<typeof patientDocumentUploadSchema>;

export const practitionerCreateSchema = z.object({
  fullName: z.string().trim().min(2).max(200),
  title: optionalText(64),
  specialty: optionalText(120),
  registrationNumber: optionalText(64),
  phone: phone.nullable().optional(),
  email: z.string().trim().toLowerCase().email().max(254).nullable().optional(),
  consultationFeeMinor: z.number().int().min(0).nullable().optional(),
  consultationFeeCurrency: z.string().trim().length(3).toUpperCase().nullable().optional(),
  userId: uuid.nullable().optional(),
});
export type PractitionerCreateInput = z.infer<typeof practitionerCreateSchema>;

export const practitionerUpdateSchema = practitionerCreateSchema
  .omit({ userId: true })
  .partial()
  .extend({
    status: z.enum(["active", "inactive", "on_leave"]).optional(),
    version: z.number().int().min(1),
  });
export type PractitionerUpdateInput = z.infer<typeof practitionerUpdateSchema>;

export const practitionerCredentialInputSchema = z.object({
  credentialType: z.enum(["medical_registration", "degree", "specialist", "license", "other"]),
  credentialNumber: z.string().trim().min(1).max(128),
  issuingAuthority: optionalText(160),
  issuedOn: dateOnly.nullable().optional(),
  expiresOn: dateOnly.nullable().optional(),
  verified: z.boolean().default(false),
});
export type PractitionerCredentialInput = z.infer<typeof practitionerCredentialInputSchema>;

export const practitionerAssignmentInputSchema = z.object({
  facilityId: uuid,
  departmentId: uuid.nullable().optional(),
  roomId: uuid.nullable().optional(),
  isPrimary: z.boolean().default(false),
});
export type PractitionerAssignmentInput = z.infer<typeof practitionerAssignmentInputSchema>;

export const practitionerAssignmentUpdateSchema = z.object({
  departmentId: uuid.nullable().optional(),
  roomId: uuid.nullable().optional(),
  isPrimary: z.boolean().optional(),
});

export const availabilityInputSchema = z
  .object({
    facilityId: uuid,
    dayOfWeek: z.number().int().min(0).max(6),
    startsAt: timeOnly,
    endsAt: timeOnly,
    slotMinutes: z.number().int().min(5).max(240).default(15),
    maxPatients: z.number().int().min(1).max(1000).nullable().optional(),
    effectiveFrom: dateOnly.nullable().optional(),
    effectiveTo: dateOnly.nullable().optional(),
  })
  .refine((v) => v.endsAt > v.startsAt, { message: "endsAt must be after startsAt" })
  .refine((v) => !v.effectiveFrom || !v.effectiveTo || v.effectiveTo >= v.effectiveFrom, {
    message: "effectiveTo must be on/after effectiveFrom",
  });
export type AvailabilityInput = z.infer<typeof availabilityInputSchema>;

export const availabilityUpdateSchema = z
  .object({
    startsAt: timeOnly.optional(),
    endsAt: timeOnly.optional(),
    slotMinutes: z.number().int().min(5).max(240).optional(),
    maxPatients: z.number().int().min(1).max(1000).nullable().optional(),
    effectiveFrom: dateOnly.nullable().optional(),
    effectiveTo: dateOnly.nullable().optional(),
  })
  .refine((v) => !v.startsAt || !v.endsAt || v.endsAt > v.startsAt, {
    message: "endsAt must be after startsAt",
  });

export const practitionerExceptionInputSchema = z
  .object({
    facilityId: uuid.nullable().optional(),
    kind: z.enum(["leave", "holiday", "exception", "extra_session"]),
    startsOn: dateOnly,
    endsOn: dateOnly,
    /** Null times = whole day. Partial leave sets both times. */
    startsAt: timeOnly.nullable().optional(),
    endsAt: timeOnly.nullable().optional(),
    reason: optionalText(240),
  })
  .refine((v) => v.endsOn >= v.startsOn, { message: "endsOn must be on/after startsOn" })
  .refine((v) => Boolean(v.startsAt) === Boolean(v.endsAt), {
    message: "startsAt and endsAt must be set together",
  })
  .refine((v) => !v.startsAt || !v.endsAt || v.endsAt > v.startsAt, {
    message: "endsAt must be after startsAt",
  });
export type PractitionerExceptionInput = z.infer<typeof practitionerExceptionInputSchema>;

export const capacityRuleInputSchema = z.object({
  facilityId: uuid.nullable().optional(),
  maxPerSession: z.number().int().min(1).max(1000).nullable().optional(),
  maxPerDay: z.number().int().min(1).max(5000).nullable().optional(),
  effectiveFrom: dateOnly.nullable().optional(),
  effectiveTo: dateOnly.nullable().optional(),
});
export type CapacityRuleInput = z.infer<typeof capacityRuleInputSchema>;

export const availabilitySlotsQuerySchema = z
  .object({
    facilityId: uuid,
    from: dateOnly,
    to: dateOnly,
  })
  .refine((v) => v.to >= v.from, { message: "to must be on/after from" })
  .refine(
    (v) => (Date.parse(`${v.to}T00:00:00Z`) - Date.parse(`${v.from}T00:00:00Z`)) / 86_400_000 <= 62,
    { message: "date range must be at most 62 days" },
  );
export type AvailabilitySlotsQuery = z.infer<typeof availabilitySlotsQuerySchema>;
