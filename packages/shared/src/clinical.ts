import { z } from "zod";

/**
 * Phase 6 schemas: consultation, prescription, diagnostics.
 *
 * Clinical-safety rule (PRD): the system only records what an
 * authorized human entered. Nothing here diagnoses, recommends
 * treatment, approves a prescription, or changes medication.
 * Signed notes / prescriptions / authorized results are never
 * overwritten: an amendment creates a new version that supersedes
 * the original, which stays retrievable.
 */

const uuid = z.string().uuid();
const dateOnly = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, "date must be YYYY-MM-DD")
  .refine((value) => !Number.isNaN(Date.parse(`${value}T00:00:00Z`)), "invalid date");
const optionalText = (max: number) => z.string().trim().max(max).nullable().optional();

export const ENCOUNTER_STATUSES = ["in_progress", "completed", "cancelled"] as const;
export type EncounterStatus = (typeof ENCOUNTER_STATUSES)[number];

/** Start a consultation from a checked-in / in-progress appointment,
 *  or from a queue entry that is being served. Exactly one source. */
export const encounterStartSchema = z
  .object({
    appointmentId: uuid.optional(),
    queueEntryId: uuid.optional(),
    chiefComplaint: optionalText(1000),
  })
  .refine((value) => Boolean(value.appointmentId) !== Boolean(value.queueEntryId), {
    message: "provide exactly one of appointmentId or queueEntryId",
  });
export type EncounterStartInput = z.infer<typeof encounterStartSchema>;

export const encounterCancelSchema = z.object({
  reason: z.string().trim().min(1).max(500),
});
export type EncounterCancelInput = z.infer<typeof encounterCancelSchema>;

export const encounterListQuerySchema = z.object({
  patientId: uuid.optional(),
  practitionerId: uuid.optional(),
  facilityId: uuid.optional(),
  status: z.enum(ENCOUNTER_STATUSES).optional(),
});
export type EncounterListQuery = z.infer<typeof encounterListQuerySchema>;

/* Clinical note ---------------------------------------------------- */

export const clinicalNoteContentSchema = z.object({
  chiefComplaint: optionalText(2000),
  symptoms: optionalText(4000),
  historyOfPresentIllness: optionalText(8000),
  examination: optionalText(8000),
  assessment: optionalText(8000),
  carePlan: optionalText(8000),
  followUpAdvice: optionalText(2000),
  followUpDate: dateOnly.nullable().optional(),
});
export type ClinicalNoteContent = z.infer<typeof clinicalNoteContentSchema>;

/** Draft autosave: partial content merge + optimistic version. */
export const clinicalNoteDraftSchema = z.object({
  version: z.number().int().min(1),
  content: clinicalNoteContentSchema,
});
export type ClinicalNoteDraftInput = z.infer<typeof clinicalNoteDraftSchema>;

export const clinicalNoteAmendSchema = z.object({
  reason: z.string().trim().min(1).max(1000),
  content: clinicalNoteContentSchema,
});
export type ClinicalNoteAmendInput = z.infer<typeof clinicalNoteAmendSchema>;

/* Vitals ----------------------------------------------------------- */

/** One observation set. Ranges reject impossible values; BMI is
 *  computed server-side from weight + height when both are present. */
export const vitalsCreateSchema = z
  .object({
    systolicBp: z.number().int().min(40).max(300).optional(),
    diastolicBp: z.number().int().min(20).max(200).optional(),
    pulseBpm: z.number().int().min(20).max(250).optional(),
    temperatureValue: z.number().min(25).max(115).optional(),
    temperatureUnit: z.enum(["C", "F"]).default("C"),
    respiratoryRate: z.number().int().min(4).max(80).optional(),
    spo2Percent: z.number().min(50).max(100).optional(),
    weightKg: z.number().min(0.5).max(500).optional(),
    heightCm: z.number().min(30).max(250).optional(),
    bloodGlucoseMgDl: z.number().min(10).max(1500).optional(),
  })
  .refine(
    (value) =>
      value.systolicBp !== undefined ||
      value.diastolicBp !== undefined ||
      value.pulseBpm !== undefined ||
      value.temperatureValue !== undefined ||
      value.respiratoryRate !== undefined ||
      value.spo2Percent !== undefined ||
      value.weightKg !== undefined ||
      value.heightCm !== undefined ||
      value.bloodGlucoseMgDl !== undefined,
    { message: "at least one vital sign is required" },
  )
  .refine(
    (value) =>
      value.systolicBp === undefined ||
      value.diastolicBp === undefined ||
      value.systolicBp > value.diastolicBp,
    { message: "systolic BP must be greater than diastolic BP" },
  )
  .refine(
    (value) =>
      value.temperatureValue === undefined ||
      (value.temperatureUnit === "C"
        ? value.temperatureValue >= 30 && value.temperatureValue <= 45
        : value.temperatureValue >= 86 && value.temperatureValue <= 113),
    { message: "temperature is outside the plausible range for its unit" },
  );
export type VitalsCreateInput = z.infer<typeof vitalsCreateSchema>;

/* Prescription ----------------------------------------------------- */

export const MEDICATION_ROUTES = [
  "oral",
  "topical",
  "inhaled",
  "injection_im",
  "injection_iv",
  "subcutaneous",
  "drops_eye",
  "drops_ear",
  "drops_nasal",
  "rectal",
  "vaginal",
  "other",
] as const;

export const FOOD_TIMINGS = [
  "before_food",
  "after_food",
  "with_food",
  "empty_stomach",
  "any_time",
] as const;

export const prescriptionItemSchema = z.object({
  medicineName: z.string().trim().min(1).max(200),
  genericName: optionalText(200),
  strength: optionalText(100),
  dosageForm: optionalText(100),
  /** Human dose instruction as written by the prescriber, e.g. "1 tablet". */
  dose: z.string().trim().min(1).max(200),
  route: z.enum(MEDICATION_ROUTES).default("oral"),
  /** Structured frequency code, e.g. "1+0+1", "BD", "TDS", "SOS". */
  frequencyCode: z.string().trim().min(1).max(50),
  /** Human frequency text, e.g. "morning and night". */
  frequencyText: optionalText(200),
  durationDays: z.number().int().min(1).max(365).optional(),
  /** Entered quantity; when omitted the API computes it from a
   *  numeric frequency code (1+0+1) x duration when possible. */
  quantity: z.number().int().min(1).max(10000).optional(),
  foodTiming: z.enum(FOOD_TIMINGS).default("any_time"),
  instructions: optionalText(1000),
});
export type PrescriptionItemInput = z.infer<typeof prescriptionItemSchema>;

export const prescriptionCreateSchema = z.object({
  encounterId: uuid,
  items: z.array(prescriptionItemSchema).min(1).max(50),
  advice: optionalText(4000),
  followUpDate: dateOnly.nullable().optional(),
  /** Required true to proceed when an item matches a recorded
   *  patient allergy. The warning is never silently bypassed. */
  confirmAllergyWarning: z.boolean().default(false),
});
export type PrescriptionCreateInput = z.infer<typeof prescriptionCreateSchema>;

export const prescriptionUpdateSchema = z.object({
  version: z.number().int().min(1),
  items: z.array(prescriptionItemSchema).min(1).max(50).optional(),
  advice: optionalText(4000),
  followUpDate: dateOnly.nullable().optional(),
  confirmAllergyWarning: z.boolean().default(false),
});
export type PrescriptionUpdateInput = z.infer<typeof prescriptionUpdateSchema>;

export const prescriptionAmendSchema = z.object({
  reason: z.string().trim().min(1).max(1000),
  items: z.array(prescriptionItemSchema).min(1).max(50).optional(),
  advice: optionalText(4000),
  followUpDate: dateOnly.nullable().optional(),
  confirmAllergyWarning: z.boolean().default(false),
});
export type PrescriptionAmendInput = z.infer<typeof prescriptionAmendSchema>;

export const prescriptionListQuerySchema = z.object({
  patientId: uuid.optional(),
  encounterId: uuid.optional(),
  status: z.enum(["draft", "signed", "amended", "cancelled"]).optional(),
});
export type PrescriptionListQuery = z.infer<typeof prescriptionListQuerySchema>;

/* Diagnostics ------------------------------------------------------ */

export const diagnosticCatalogCreateSchema = z.object({
  code: z
    .string()
    .trim()
    .min(1)
    .max(50)
    .regex(/^[A-Za-z0-9][A-Za-z0-9_-]*$/, "code must be alphanumeric, dash or underscore"),
  name: z.string().trim().min(1).max(200),
  category: optionalText(100),
  specimenType: optionalText(100),
  /** Price in integer minor units (Phase 7 billing link). */
  priceMinor: z.number().int().min(0),
  currency: z
    .string()
    .trim()
    .length(3)
    .transform((value) => value.toUpperCase())
    .default("BDT"),
  referenceRange: optionalText(500),
  turnaroundHours: z
    .number()
    .int()
    .min(1)
    .max(24 * 30)
    .optional(),
});
export type DiagnosticCatalogCreateInput = z.infer<typeof diagnosticCatalogCreateSchema>;

export const diagnosticCatalogUpdateSchema = diagnosticCatalogCreateSchema
  .omit({ code: true })
  .partial()
  .extend({ status: z.enum(["active", "inactive"]).optional() });
export type DiagnosticCatalogUpdateInput = z.infer<typeof diagnosticCatalogUpdateSchema>;

export const diagnosticCatalogListQuerySchema = z.object({
  query: z.string().trim().max(200).optional(),
  status: z.enum(["active", "inactive"]).optional(),
});
export type DiagnosticCatalogListQuery = z.infer<typeof diagnosticCatalogListQuerySchema>;

export const DIAGNOSTIC_PRIORITIES = ["routine", "urgent", "stat"] as const;

/** Order from an encounter, or standalone for a patient at a facility. */
export const diagnosticOrderCreateSchema = z
  .object({
    encounterId: uuid.optional(),
    patientId: uuid.optional(),
    facilityId: uuid.optional(),
    practitionerId: uuid.optional(),
    catalogItemIds: z.array(uuid).min(1).max(50),
    priority: z.enum(DIAGNOSTIC_PRIORITIES).default("routine"),
    /** Restricted clinical detail: only diagnostics/encounters
     *  readers ever receive it. */
    clinicalIndication: optionalText(2000),
  })
  .refine((value) => Boolean(value.encounterId) || Boolean(value.patientId && value.facilityId), {
    message: "provide encounterId, or patientId + facilityId",
  });
export type DiagnosticOrderCreateInput = z.infer<typeof diagnosticOrderCreateSchema>;

export const diagnosticOrderListQuerySchema = z.object({
  patientId: uuid.optional(),
  encounterId: uuid.optional(),
  facilityId: uuid.optional(),
  status: z
    .enum(["ordered", "collected", "processing", "completed", "reviewed", "cancelled"])
    .optional(),
});
export type DiagnosticOrderListQuery = z.infer<typeof diagnosticOrderListQuerySchema>;

export const specimenCollectSchema = z.object({
  specimenId: z.string().trim().min(1).max(100),
});
export type SpecimenCollectInput = z.infer<typeof specimenCollectSchema>;

export const diagnosticCancelSchema = z.object({
  reason: z.string().trim().min(1).max(500),
});
export type DiagnosticCancelInput = z.infer<typeof diagnosticCancelSchema>;

export const RESULT_FLAGS = ["normal", "high", "low", "critical"] as const;
export type ResultFlag = (typeof RESULT_FLAGS)[number];

export const diagnosticResultEnterSchema = z.object({
  value: z.string().trim().min(1).max(500),
  numericValue: z.number().optional(),
  unit: optionalText(50),
  /** Snapshot taken at entry time; defaults to the catalog range. */
  referenceRange: optionalText(500),
  flag: z.enum(RESULT_FLAGS).default("normal"),
  interpretation: optionalText(2000),
});
export type DiagnosticResultEnterInput = z.infer<typeof diagnosticResultEnterSchema>;

export const diagnosticResultAmendSchema = diagnosticResultEnterSchema.extend({
  reason: z.string().trim().min(1).max(1000),
});
export type DiagnosticResultAmendInput = z.infer<typeof diagnosticResultAmendSchema>;

export const prescriptionSignSchema = z.object({
  confirmAllergyWarning: z.boolean().default(false),
});
export type PrescriptionSignInput = z.infer<typeof prescriptionSignSchema>;
