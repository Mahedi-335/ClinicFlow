import type { AuditEvent } from "../auth/store";

/**
 * Storage boundary for Phase 4 (patients + practitioners).
 * PgClinicStore runs tenant transactions with RLS context;
 * MemoryClinicStore backs unit tests without a database.
 * Organization id always comes from the authenticated membership.
 */

export interface PatientRecord {
  id: string;
  organizationId: string;
  patientNumber: string;
  fullName: string;
  dateOfBirth: string | null;
  sex: string | null;
  bloodGroup: string | null;
  phone: string | null;
  email: string | null;
  addressLine: string | null;
  city: string | null;
  emergencyContactName: string | null;
  emergencyContactPhone: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface PatientContactRecord {
  id: string;
  organizationId: string;
  patientId: string;
  contactType: string;
  value: string;
  isPrimary: boolean;
}

export interface PatientIdentifierRecord {
  id: string;
  organizationId: string;
  patientId: string;
  identifierType: string;
  identifierValue: string;
  issuingAuthority: string | null;
}

export interface AllergyRecord {
  id: string;
  organizationId: string;
  patientId: string;
  substance: string;
  reaction: string | null;
  severity: string | null;
  recordedByUserId: string | null;
  createdAt: Date;
}

export interface ConditionRecord {
  id: string;
  organizationId: string;
  patientId: string;
  name: string;
  code: string | null;
  status: string;
  diagnosedOn: string | null;
  notes: string | null;
  recordedByUserId: string | null;
  createdAt: Date;
}

export interface MedicalHistoryRecord {
  id: string;
  organizationId: string;
  patientId: string;
  category: string;
  title: string;
  description: string | null;
  occurredOn: string | null;
  recordedByUserId: string | null;
  createdAt: Date;
}

export interface PatientDocumentRecord {
  id: string;
  organizationId: string;
  facilityId: string | null;
  patientId: string;
  documentType: string;
  title: string;
  storageKey: string;
  mimeType: string;
  sizeBytes: number;
  checksumSha256: string | null;
  uploadedByUserId: string | null;
  createdAt: Date;
}

export interface PractitionerRecord {
  id: string;
  organizationId: string;
  userId: string | null;
  fullName: string;
  title: string | null;
  specialty: string | null;
  registrationNumber: string | null;
  phone: string | null;
  email: string | null;
  consultationFeeMinor: number | null;
  consultationFeeCurrency: string | null;
  status: string;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface CredentialRecord {
  id: string;
  organizationId: string;
  practitionerId: string;
  credentialType: string;
  credentialNumber: string;
  issuingAuthority: string | null;
  issuedOn: string | null;
  expiresOn: string | null;
  verified: boolean;
}

export interface AssignmentRecord {
  id: string;
  organizationId: string;
  practitionerId: string;
  facilityId: string;
  departmentId: string | null;
  roomId: string | null;
  isPrimary: boolean;
}

export interface AvailabilityRecord {
  id: string;
  organizationId: string;
  practitionerId: string;
  facilityId: string;
  dayOfWeek: number;
  startsAt: string;
  endsAt: string;
  slotMinutes: number;
  maxPatients: number | null;
  effectiveFrom: string | null;
  effectiveTo: string | null;
}

export interface ExceptionRecord {
  id: string;
  organizationId: string;
  practitionerId: string;
  facilityId: string | null;
  kind: "leave" | "holiday" | "exception" | "extra_session";
  startsOn: string;
  endsOn: string;
  startsAt: string | null;
  endsAt: string | null;
  reason: string | null;
}

export interface CapacityRuleRecord {
  id: string;
  organizationId: string;
  practitionerId: string;
  facilityId: string | null;
  maxPerSession: number | null;
  maxPerDay: number | null;
  effectiveFrom: string | null;
  effectiveTo: string | null;
}

/* Phase 5: appointments, queue, reminders -------------------------- */

export type AppointmentStatus =
  "requested" | "confirmed" | "checked_in" | "in_progress" | "completed" | "cancelled" | "no_show";

export type QueueEntryStatus =
  "waiting" | "called" | "serving" | "skipped" | "completed" | "cancelled";

export interface AppointmentRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  patientId: string;
  practitionerId: string;
  departmentId: string | null;
  roomId: string | null;
  status: AppointmentStatus;
  startsAt: Date;
  endsAt: Date;
  reasonCategory: string;
  /** Restricted: only serialized for encounters.read principals. */
  reasonDetail: string | null;
  source: string;
  priority: number;
  idempotencyKey: string | null;
  createdByUserId: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface AppointmentHistoryRecord {
  id: string;
  organizationId: string;
  appointmentId: string;
  fromStatus: AppointmentStatus | null;
  toStatus: AppointmentStatus;
  changedByUserId: string | null;
  note: string | null;
  metadata: Record<string, unknown> | null;
  createdAt: Date;
}

export interface QueueRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  practitionerId: string | null;
  departmentId: string | null;
  roomId: string | null;
  serviceDate: string;
  status: string;
  createdAt: Date;
  updatedAt: Date;
}

export interface QueueEntryRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  queueId: string;
  patientId: string;
  appointmentId: string | null;
  tokenNumber: number;
  serviceDate: string;
  status: QueueEntryStatus;
  priority: number;
  checkedInAt: Date;
  calledAt: Date | null;
  recallCount: number;
  servingAt: Date | null;
  skippedAt: Date | null;
  completedAt: Date | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface ReminderRecord {
  id: string;
  organizationId: string;
  facilityId: string | null;
  patientId: string | null;
  appointmentId: string | null;
  channel: string;
  status: string;
  templateCode: string;
  title: string;
  body: string;
  scheduledAt: Date | null;
  dedupeKey: string | null;
  createdAt: Date;
  updatedAt: Date;
}

export interface RoomRef {
  id: string;
  organizationId: string;
  facilityId: string;
  departmentId: string | null;
  name: string;
}

export interface FacilityRef {
  id: string;
  organizationId: string;
  name: string;
  timezone: string;
  status: string;
}

export class ClinicStoreConflict extends Error {
  constructor(message: string) {
    super(message);
    this.name = "ClinicStoreConflict";
  }
}

export interface ClinicStore {
  withTenant<T>(organizationId: string, work: (tx: ClinicStore) => Promise<T>): Promise<T>;
  audit(event: AuditEvent): Promise<void>;
  listAuditActions(organizationId: string): Promise<string[]>;

  findFacility(organizationId: string, facilityId: string): Promise<FacilityRef | null>;
  /** Department/room must belong to the given facility in this org. */
  departmentInFacility(
    organizationId: string,
    facilityId: string,
    departmentId: string,
  ): Promise<boolean>;
  roomInFacility(
    organizationId: string,
    facilityId: string,
    roomId: string,
    departmentId?: string | null,
  ): Promise<boolean>;

  /** Atomically allocate the next patient-number value for the org. */
  allocatePatientNumberValue(organizationId: string): Promise<number>;
  createPatient(patient: PatientRecord): Promise<void>;
  findPatient(organizationId: string, patientId: string): Promise<PatientRecord | null>;
  /** Optimistic update; returns null on version mismatch / not found. */
  updatePatient(
    organizationId: string,
    patientId: string,
    expectedVersion: number,
    patch: Partial<PatientRecord>,
  ): Promise<PatientRecord | null>;
  searchPatients(
    organizationId: string,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<{ items: PatientRecord[]; total: number }>;
  /** Candidates sharing phone, or full name + date of birth, or an
   *  identifier value. Used for the duplicate warning only. */
  findDuplicateCandidates(
    organizationId: string,
    input: {
      fullName: string;
      dateOfBirth: string | null;
      phones: string[];
      identifierValues: string[];
    },
  ): Promise<PatientRecord[]>;

  createContact(contact: PatientContactRecord): Promise<void>;
  listContacts(organizationId: string, patientId: string): Promise<PatientContactRecord[]>;
  deleteContact(organizationId: string, patientId: string, contactId: string): Promise<boolean>;
  createIdentifier(identifier: PatientIdentifierRecord): Promise<void>;
  listIdentifiers(organizationId: string, patientId: string): Promise<PatientIdentifierRecord[]>;
  deleteIdentifier(
    organizationId: string,
    patientId: string,
    identifierId: string,
  ): Promise<boolean>;

  createAllergy(allergy: AllergyRecord): Promise<void>;
  listAllergies(organizationId: string, patientId: string): Promise<AllergyRecord[]>;
  createCondition(condition: ConditionRecord): Promise<void>;
  listConditions(organizationId: string, patientId: string): Promise<ConditionRecord[]>;
  createMedicalHistory(entry: MedicalHistoryRecord): Promise<void>;
  listMedicalHistory(organizationId: string, patientId: string): Promise<MedicalHistoryRecord[]>;

  createDocument(document: PatientDocumentRecord): Promise<void>;
  listDocuments(organizationId: string, patientId: string): Promise<PatientDocumentRecord[]>;
  findDocument(
    organizationId: string,
    patientId: string,
    documentId: string,
  ): Promise<PatientDocumentRecord | null>;
  recordDocumentAccess(input: {
    organizationId: string;
    documentId: string;
    userId: string | null;
    action: string;
    ipAddress: string | null;
  }): Promise<void>;
  listDocumentAccessActions(organizationId: string, documentId: string): Promise<string[]>;

  createPractitioner(practitioner: PractitionerRecord): Promise<void>;
  findPractitioner(
    organizationId: string,
    practitionerId: string,
  ): Promise<PractitionerRecord | null>;
  listPractitioners(
    organizationId: string,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<{ items: PractitionerRecord[]; total: number }>;
  updatePractitioner(
    organizationId: string,
    practitionerId: string,
    expectedVersion: number,
    patch: Partial<PractitionerRecord>,
  ): Promise<PractitionerRecord | null>;

  createCredential(credential: CredentialRecord): Promise<void>;
  listCredentials(organizationId: string, practitionerId: string): Promise<CredentialRecord[]>;
  deleteCredential(
    organizationId: string,
    practitionerId: string,
    credentialId: string,
  ): Promise<boolean>;

  createAssignment(assignment: AssignmentRecord): Promise<void>;
  listAssignments(organizationId: string, practitionerId: string): Promise<AssignmentRecord[]>;
  findAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
  ): Promise<AssignmentRecord | null>;
  updateAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
    patch: Partial<AssignmentRecord>,
  ): Promise<AssignmentRecord | null>;
  deleteAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
  ): Promise<boolean>;

  createAvailability(availability: AvailabilityRecord): Promise<void>;
  listAvailability(
    organizationId: string,
    practitionerId: string,
    facilityId?: string,
  ): Promise<AvailabilityRecord[]>;
  updateAvailability(
    organizationId: string,
    practitionerId: string,
    availabilityId: string,
    patch: Partial<AvailabilityRecord>,
  ): Promise<AvailabilityRecord | null>;
  deleteAvailability(
    organizationId: string,
    practitionerId: string,
    availabilityId: string,
  ): Promise<boolean>;

  createException(exception: ExceptionRecord): Promise<void>;
  listExceptions(organizationId: string, practitionerId: string): Promise<ExceptionRecord[]>;
  deleteException(
    organizationId: string,
    practitionerId: string,
    exceptionId: string,
  ): Promise<boolean>;

  upsertCapacityRule(rule: CapacityRuleRecord): Promise<CapacityRuleRecord>;
  listCapacityRules(organizationId: string, practitionerId: string): Promise<CapacityRuleRecord[]>;

  /** Booked (not cancelled/no-show) appointments for capacity math.
   *  Date/times are facility-local wall time. */
  findRoom(organizationId: string, roomId: string): Promise<RoomRef | null>;

  /* Appointments */
  /** Insert; overlap/idempotency conflicts throw ClinicStoreConflict. */
  createAppointment(appointment: AppointmentRecord): Promise<void>;
  findAppointment(organizationId: string, appointmentId: string): Promise<AppointmentRecord | null>;
  findAppointmentByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<AppointmentRecord | null>;
  listAppointments(input: {
    organizationId: string;
    facilityId?: string;
    practitionerId?: string;
    patientId?: string;
    status?: string;
    fromUtc?: Date;
    toUtc?: Date;
  }): Promise<AppointmentRecord[]>;
  /** Patch + version bump; overlap conflicts throw ClinicStoreConflict. */
  updateAppointment(
    organizationId: string,
    appointmentId: string,
    patch: Partial<AppointmentRecord>,
  ): Promise<AppointmentRecord | null>;
  createAppointmentHistory(entry: AppointmentHistoryRecord): Promise<void>;
  listAppointmentHistory(
    organizationId: string,
    appointmentId: string,
  ): Promise<AppointmentHistoryRecord[]>;
  countPatientNoShows(organizationId: string, patientId: string): Promise<number>;

  /* Queue */
  findQueue(input: {
    organizationId: string;
    facilityId: string;
    practitionerId: string;
    serviceDate: string;
  }): Promise<QueueRecord | null>;
  findQueueById(organizationId: string, queueId: string): Promise<QueueRecord | null>;
  createQueue(queue: QueueRecord): Promise<void>;
  listQueues(input: {
    organizationId: string;
    facilityId: string;
    practitionerId?: string;
    serviceDate: string;
  }): Promise<QueueRecord[]>;
  /** Atomically allocate the next token number for a queue. */
  allocateTokenNumber(organizationId: string, queueId: string): Promise<number>;
  createQueueEntry(entry: QueueEntryRecord): Promise<void>;
  findQueueEntry(organizationId: string, entryId: string): Promise<QueueEntryRecord | null>;
  findActiveEntryForAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<QueueEntryRecord | null>;
  listQueueEntries(organizationId: string, queueId: string): Promise<QueueEntryRecord[]>;
  updateQueueEntry(
    organizationId: string,
    entryId: string,
    patch: Partial<QueueEntryRecord>,
  ): Promise<QueueEntryRecord | null>;

  /* Reminders (scheduled notification rows; sending is Phase 7) */
  /** Insert unless dedupeKey already exists; returns true if created. */
  createReminder(reminder: ReminderRecord): Promise<boolean>;
  listReminders(organizationId: string, appointmentId: string): Promise<ReminderRecord[]>;
  /** Cancel still-scheduled reminders; returns how many. */
  cancelScheduledReminders(organizationId: string, appointmentId: string): Promise<number>;

  countBookedAppointments(input: {
    organizationId: string;
    practitionerId: string;
    facilityId: string;
    serviceDate: string;
    timezone: string;
    startsAt?: string;
    endsAt?: string;
  }): Promise<number>;
}

export const CLINIC_STORE = "CLINIC_STORE";
