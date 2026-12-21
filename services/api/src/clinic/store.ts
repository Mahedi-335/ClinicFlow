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
  addressLine?: string | null;
  city?: string | null;
  phone?: string | null;
}

/* Phase 6: consultation, prescription, diagnostics ---------------- */

export type EncounterStatus = "in_progress" | "completed" | "cancelled";

export interface EncounterRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  patientId: string;
  practitionerId: string;
  appointmentId: string | null;
  queueEntryId: string | null;
  status: EncounterStatus;
  chiefComplaint: string | null;
  startedAt: Date;
  completedAt: Date | null;
  cancelledAt: Date | null;
  cancelReason: string | null;
  createdByUserId: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface ObservationRecord {
  id: string;
  organizationId: string;
  encounterId: string;
  patientId: string;
  setId: string;
  code: string;
  display: string;
  valueNumber: number | null;
  valueText: string | null;
  unit: string | null;
  recordedByUserId: string | null;
  recordedAt: Date;
}

export interface ClinicalNoteContentRecord {
  chiefComplaint?: string | null;
  symptoms?: string | null;
  historyOfPresentIllness?: string | null;
  examination?: string | null;
  assessment?: string | null;
  carePlan?: string | null;
  followUpAdvice?: string | null;
  followUpDate?: string | null;
}

export interface ClinicalNoteRecord {
  id: string;
  organizationId: string;
  encounterId: string;
  patientId: string;
  authorUserId: string | null;
  status: "draft" | "final" | "superseded";
  content: ClinicalNoteContentRecord;
  noteVersion: number;
  supersedesId: string | null;
  amendmentReason: string | null;
  signedAt: Date | null;
  signedByUserId: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface PrescriptionRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  encounterId: string | null;
  patientId: string;
  practitionerId: string;
  status: "draft" | "signed" | "amended" | "cancelled";
  prescriptionNumber: string | null;
  prescriptionVersion: number;
  supersedesId: string | null;
  amendmentReason: string | null;
  advice: string | null;
  followUpDate: string | null;
  allergyWarningConfirmed: boolean;
  signedAt: Date | null;
  signedByUserId: string | null;
  createdByUserId: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface PrescriptionItemRecord {
  id: string;
  organizationId: string;
  prescriptionId: string;
  medicineName: string;
  genericName: string | null;
  strength: string | null;
  dosageForm: string | null;
  dose: string;
  route: string;
  frequencyCode: string;
  frequencyText: string | null;
  durationDays: number | null;
  quantity: number | null;
  foodTiming: string;
  instructions: string | null;
  sortOrder: number;
}

export interface DiagnosticCatalogRecord {
  id: string;
  organizationId: string;
  code: string;
  name: string;
  category: string | null;
  specimenType: string | null;
  priceMinor: number;
  currency: string;
  referenceRange: string | null;
  turnaroundHours: number | null;
  status: string;
  createdAt: Date;
  updatedAt: Date;
}

export type DiagnosticStatus =
  "ordered" | "collected" | "processing" | "completed" | "reviewed" | "cancelled";

export interface DiagnosticOrderRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  patientId: string;
  encounterId: string | null;
  practitionerId: string | null;
  orderedByUserId: string | null;
  status: DiagnosticStatus;
  priority: string;
  /** Restricted: only clinical/diagnostics readers receive it. */
  clinicalIndication: string | null;
  cancelReason: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface DiagnosticOrderItemRecord {
  id: string;
  organizationId: string;
  orderId: string;
  catalogItemId: string;
  status: DiagnosticStatus;
  priceMinor: number;
  currency: string;
  specimenId: string | null;
  collectedByUserId: string | null;
  collectedAt: Date | null;
  processingAt: Date | null;
  completedAt: Date | null;
  cancelReason: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface DiagnosticResultRecord {
  id: string;
  organizationId: string;
  orderItemId: string;
  patientId: string;
  resultStatus: "entered" | "authorized" | "amended" | "superseded";
  value: string;
  numericValue: number | null;
  unit: string | null;
  referenceRange: string | null;
  flag: "normal" | "high" | "low" | "critical";
  interpretation: string | null;
  enteredByUserId: string | null;
  enteredAt: Date | null;
  authorizedByUserId: string | null;
  authorizedAt: Date | null;
  supersedesId: string | null;
  amendmentReason: string | null;
  resultVersion: number;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface NotificationRecord {
  id: string;
  organizationId: string;
  facilityId: string | null;
  recipientUserId: string | null;
  patientId: string | null;
  channel: string;
  status: string;
  templateCode: string;
  title: string;
  body: string;
  payload: Record<string, unknown>;
  scheduledAt: Date | null;
  dedupeKey: string | null;
  createdAt: Date;
}

export interface OrganizationRef {
  id: string;
  name: string;
  timezone: string;
  defaultCurrency: string;
}

/* Phase 7: billing, notifications, reports, audit ----------------- */

export interface ServiceCatalogRecord {
  id: string;
  organizationId: string;
  facilityId: string | null;
  code: string;
  name: string;
  category: string;
  priceMinor: number;
  currency: string;
  taxRateBps: number;
  diagnosticCatalogItemId: string | null;
  status: string;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export type InvoiceStatus = "draft" | "issued" | "partially_paid" | "paid" | "void" | "refunded";

export interface InvoiceRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  patientId: string;
  encounterId: string | null;
  appointmentId: string | null;
  practitionerId: string | null;
  invoiceNumber: string | null;
  status: InvoiceStatus;
  currency: string;
  subtotalMinor: number;
  discountMinor: number;
  taxMinor: number;
  totalMinor: number;
  /** Signed post-issue adjustment sum (credit negative, debit positive). */
  adjustmentMinor: number;
  /** Net paid cached from the ledger: payments - approved refunds. */
  paidMinor: number;
  issuedAt: Date | null;
  dueAt: Date | null;
  voidReason: string | null;
  voidedAt: Date | null;
  voidedByUserId: string | null;
  createdByUserId: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface InvoiceItemRecord {
  id: string;
  organizationId: string;
  invoiceId: string;
  serviceCatalogItemId: string | null;
  description: string;
  category: string;
  quantity: number;
  unitPriceMinor: number;
  lineTotalMinor: number;
  discountMinor: number;
  taxRateBps: number;
  taxMinor: number;
  currency: string;
  /** Double-billing guard: e.g. encounter_consultation / diagnostic_order_item. */
  sourceType: string | null;
  sourceId: string | null;
  sortOrder: number;
  createdAt: Date;
}

export interface InvoiceAdjustmentRecord {
  id: string;
  organizationId: string;
  invoiceId: string;
  kind: "credit" | "debit" | "write_off";
  amountMinor: number;
  currency: string;
  reason: string;
  createdByUserId: string | null;
  createdAt: Date;
}

export interface PaymentRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  invoiceId: string;
  patientId: string;
  method: string;
  amountMinor: number;
  currency: string;
  reference: string | null;
  idempotencyKey: string | null;
  receivedByUserId: string | null;
  receivedAt: Date;
  createdAt: Date;
}

export interface RefundRecord {
  id: string;
  organizationId: string;
  facilityId: string | null;
  paymentId: string | null;
  invoiceId: string;
  amountMinor: number;
  currency: string;
  reason: string;
  status: "requested" | "approved" | "rejected";
  method: string;
  returnReference: string | null;
  requestedByUserId: string | null;
  requestedAt: Date;
  approvedByUserId: string | null;
  decidedAt: Date | null;
  decisionNote: string | null;
  refundedAt: Date | null;
  idempotencyKey: string | null;
  version: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface NotificationFullRecord extends NotificationRecord {
  appointmentId: string | null;
  attemptCount: number;
  maxAttempts: number;
  nextAttemptAt: Date | null;
  lastAttemptAt: Date | null;
  deliveredAt: Date | null;
  failureReason: string | null;
  recipientAddress: string | null;
  critical: boolean;
  sentAt: Date | null;
  /** Notification-centre read state; null = unread. */
  readAt: Date | null;
  readByUserId: string | null;
  updatedAt: Date;
}

export interface NotificationAttemptRecord {
  id: string;
  organizationId: string;
  notificationId: string;
  attemptNumber: number;
  status: string;
  provider: string;
  error: string | null;
  attemptedAt: Date;
}

export interface NotificationPreferenceRecord {
  id: string;
  organizationId: string;
  patientId: string;
  channel: string;
  optedOut: boolean;
  updatedByUserId: string | null;
  createdAt: Date;
  updatedAt: Date;
}

export interface ReportExportJobRecord {
  id: string;
  organizationId: string;
  facilityId: string | null;
  requestedByUserId: string | null;
  reportType: string;
  format: string;
  params: Record<string, unknown>;
  status: "pending" | "processing" | "completed" | "failed";
  resultContent: string | null;
  resultSizeBytes: number | null;
  rowCount: number | null;
  error: string | null;
  createdAt: Date;
  startedAt: Date | null;
  completedAt: Date | null;
}

export interface DataExportRequestRecord {
  id: string;
  organizationId: string;
  patientId: string | null;
  scope: "patient" | "organization";
  status: "requested" | "approved" | "ready" | "rejected";
  reason: string | null;
  requestedByUserId: string | null;
  decidedByUserId: string | null;
  decidedAt: Date | null;
  decisionNote: string | null;
  bundle: Record<string, unknown> | null;
  createdAt: Date;
  updatedAt: Date;
}

export interface AuditLogRecord {
  id: string;
  organizationId: string;
  facilityId: string | null;
  actorUserId: string | null;
  action: string;
  entityType: string;
  entityId: string | null;
  after: Record<string, unknown> | null;
  createdAt: Date;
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
  updateCredential(
    organizationId: string,
    practitionerId: string,
    credentialId: string,
    patch: Omit<CredentialRecord, "id" | "organizationId" | "practitionerId">,
  ): Promise<CredentialRecord | null>;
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

  /* Consultation (Phase 6) */
  findOrganization(organizationId: string): Promise<OrganizationRef | null>;
  /** Insert; a second active encounter for the appointment conflicts. */
  createEncounter(encounter: EncounterRecord): Promise<void>;
  findEncounter(organizationId: string, encounterId: string): Promise<EncounterRecord | null>;
  findActiveEncounterForAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<EncounterRecord | null>;
  listEncounters(input: {
    organizationId: string;
    patientId?: string;
    practitionerId?: string;
    facilityId?: string;
    status?: string;
    limit?: number;
  }): Promise<EncounterRecord[]>;
  updateEncounter(
    organizationId: string,
    encounterId: string,
    patch: Partial<EncounterRecord>,
  ): Promise<EncounterRecord | null>;

  createObservations(observations: ObservationRecord[]): Promise<void>;
  listObservations(organizationId: string, encounterId: string): Promise<ObservationRecord[]>;

  createClinicalNote(note: ClinicalNoteRecord): Promise<void>;
  findClinicalNote(organizationId: string, noteId: string): Promise<ClinicalNoteRecord | null>;
  /** Latest note for the encounter (draft if present, else final). */
  findCurrentNote(organizationId: string, encounterId: string): Promise<ClinicalNoteRecord | null>;
  listClinicalNotes(organizationId: string, encounterId: string): Promise<ClinicalNoteRecord[]>;
  /** Optimistic draft update; null on version mismatch / not draft. */
  updateClinicalNoteDraft(
    organizationId: string,
    noteId: string,
    expectedVersion: number,
    content: ClinicalNoteContentRecord,
  ): Promise<ClinicalNoteRecord | null>;
  updateClinicalNote(
    organizationId: string,
    noteId: string,
    patch: Partial<ClinicalNoteRecord>,
  ): Promise<ClinicalNoteRecord | null>;

  /* Prescriptions (Phase 6) */
  allocatePrescriptionNumberValue(organizationId: string): Promise<number>;
  createPrescription(
    prescription: PrescriptionRecord,
    items: PrescriptionItemRecord[],
  ): Promise<void>;
  findPrescription(
    organizationId: string,
    prescriptionId: string,
  ): Promise<PrescriptionRecord | null>;
  listPrescriptions(input: {
    organizationId: string;
    patientId?: string;
    encounterId?: string;
    status?: string;
  }): Promise<PrescriptionRecord[]>;
  listPrescriptionItems(
    organizationId: string,
    prescriptionId: string,
  ): Promise<PrescriptionItemRecord[]>;
  /** Replace draft items + fields with optimistic version check. */
  updatePrescriptionDraft(
    organizationId: string,
    prescriptionId: string,
    expectedVersion: number,
    patch: Partial<PrescriptionRecord>,
    items: PrescriptionItemRecord[] | null,
  ): Promise<PrescriptionRecord | null>;
  updatePrescription(
    organizationId: string,
    prescriptionId: string,
    patch: Partial<PrescriptionRecord>,
  ): Promise<PrescriptionRecord | null>;
  /** All versions sharing a prescription number, oldest first. */
  listPrescriptionVersions(
    organizationId: string,
    prescriptionNumber: string,
  ): Promise<PrescriptionRecord[]>;

  /* Diagnostics (Phase 6) */
  createDiagnosticCatalogItem(item: DiagnosticCatalogRecord): Promise<void>;
  findDiagnosticCatalogItem(
    organizationId: string,
    catalogItemId: string,
  ): Promise<DiagnosticCatalogRecord | null>;
  listDiagnosticCatalogItems(input: {
    organizationId: string;
    query?: string;
    status?: string;
  }): Promise<DiagnosticCatalogRecord[]>;
  updateDiagnosticCatalogItem(
    organizationId: string,
    catalogItemId: string,
    patch: Partial<DiagnosticCatalogRecord>,
  ): Promise<DiagnosticCatalogRecord | null>;

  createDiagnosticOrder(
    order: DiagnosticOrderRecord,
    items: DiagnosticOrderItemRecord[],
  ): Promise<void>;
  findDiagnosticOrder(
    organizationId: string,
    orderId: string,
  ): Promise<DiagnosticOrderRecord | null>;
  listDiagnosticOrders(input: {
    organizationId: string;
    patientId?: string;
    encounterId?: string;
    facilityId?: string;
    status?: string;
  }): Promise<DiagnosticOrderRecord[]>;
  updateDiagnosticOrder(
    organizationId: string,
    orderId: string,
    patch: Partial<DiagnosticOrderRecord>,
  ): Promise<DiagnosticOrderRecord | null>;
  listDiagnosticOrderItems(
    organizationId: string,
    orderId: string,
  ): Promise<DiagnosticOrderItemRecord[]>;
  findDiagnosticOrderItem(
    organizationId: string,
    itemId: string,
  ): Promise<DiagnosticOrderItemRecord | null>;
  updateDiagnosticOrderItem(
    organizationId: string,
    itemId: string,
    patch: Partial<DiagnosticOrderItemRecord>,
  ): Promise<DiagnosticOrderItemRecord | null>;

  createDiagnosticResult(result: DiagnosticResultRecord): Promise<void>;
  findDiagnosticResult(
    organizationId: string,
    resultId: string,
  ): Promise<DiagnosticResultRecord | null>;
  /** Current (non-superseded) result for an order item, if any. */
  findCurrentResultForItem(
    organizationId: string,
    orderItemId: string,
  ): Promise<DiagnosticResultRecord | null>;
  listDiagnosticResults(
    organizationId: string,
    orderItemId: string,
  ): Promise<DiagnosticResultRecord[]>;
  updateDiagnosticResult(
    organizationId: string,
    resultId: string,
    patch: Partial<DiagnosticResultRecord>,
  ): Promise<DiagnosticResultRecord | null>;

  /** Generic notification row (critical results); sending is Phase 7. */
  createNotification(notification: NotificationRecord): Promise<boolean>;
  listNotifications(organizationId: string, templateCode?: string): Promise<NotificationRecord[]>;

  /* Billing (Phase 7) */
  createServiceCatalogItem(item: ServiceCatalogRecord): Promise<void>;
  findServiceCatalogItem(
    organizationId: string,
    itemId: string,
  ): Promise<ServiceCatalogRecord | null>;
  listServiceCatalogItems(input: {
    organizationId: string;
    facilityId?: string;
    category?: string;
    status?: string;
    query?: string;
  }): Promise<ServiceCatalogRecord[]>;
  updateServiceCatalogItem(
    organizationId: string,
    itemId: string,
    expectedVersion: number,
    patch: Partial<ServiceCatalogRecord>,
  ): Promise<ServiceCatalogRecord | null>;

  allocateInvoiceNumberValue(organizationId: string): Promise<number>;
  /** Insert invoice + lines; a duplicate source link conflicts. */
  createInvoice(invoice: InvoiceRecord, items: InvoiceItemRecord[]): Promise<void>;
  findInvoice(organizationId: string, invoiceId: string): Promise<InvoiceRecord | null>;
  listInvoices(input: {
    organizationId: string;
    facilityId?: string;
    patientId?: string;
    status?: string;
    page: number;
    pageSize: number;
  }): Promise<{ items: InvoiceRecord[]; total: number }>;
  /** All invoices in range for reports (bounded by caller filters). */
  listInvoicesInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<InvoiceRecord[]>;
  listInvoiceItems(organizationId: string, invoiceId: string): Promise<InvoiceItemRecord[]>;
  /** Replace draft lines + totals with optimistic version check. */
  updateInvoiceDraft(
    organizationId: string,
    invoiceId: string,
    expectedVersion: number,
    patch: Partial<InvoiceRecord>,
    items: InvoiceItemRecord[] | null,
  ): Promise<InvoiceRecord | null>;
  updateInvoice(
    organizationId: string,
    invoiceId: string,
    patch: Partial<InvoiceRecord>,
  ): Promise<InvoiceRecord | null>;
  /** Release double-billing source links when an invoice is voided. */
  clearInvoiceItemSources(organizationId: string, invoiceId: string): Promise<void>;
  findInvoiceItemBySource(
    organizationId: string,
    sourceType: string,
    sourceId: string,
  ): Promise<InvoiceItemRecord | null>;

  createInvoiceAdjustment(adjustment: InvoiceAdjustmentRecord): Promise<void>;
  listInvoiceAdjustments(
    organizationId: string,
    invoiceId: string,
  ): Promise<InvoiceAdjustmentRecord[]>;

  /** Append-only ledger insert; idempotency conflict throws. */
  createPayment(payment: PaymentRecord): Promise<void>;
  findPaymentByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<PaymentRecord | null>;
  listPayments(organizationId: string, invoiceId: string): Promise<PaymentRecord[]>;
  listPaymentsInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<PaymentRecord[]>;

  createRefund(refund: RefundRecord): Promise<void>;
  findRefund(organizationId: string, refundId: string): Promise<RefundRecord | null>;
  findRefundByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<RefundRecord | null>;
  listRefunds(organizationId: string, invoiceId: string): Promise<RefundRecord[]>;
  listRefundsInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<RefundRecord[]>;
  updateRefund(
    organizationId: string,
    refundId: string,
    patch: Partial<RefundRecord>,
  ): Promise<RefundRecord | null>;

  /* Notifications (Phase 7 delivery) */
  createNotificationFull(notification: NotificationFullRecord): Promise<boolean>;
  findNotification(
    organizationId: string,
    notificationId: string,
  ): Promise<NotificationFullRecord | null>;
  listNotificationsFull(input: {
    organizationId: string;
    facilityId?: string;
    patientId?: string;
    channel?: string;
    status?: string;
    templateCode?: string;
    page: number;
    pageSize: number;
  }): Promise<{ items: NotificationFullRecord[]; total: number }>;
  /** Due scheduled/pending/retry notifications, oldest first. */
  listDueNotifications(
    organizationId: string,
    asOf: Date,
    limit: number,
  ): Promise<NotificationFullRecord[]>;
  updateNotification(
    organizationId: string,
    notificationId: string,
    patch: Partial<NotificationFullRecord>,
  ): Promise<NotificationFullRecord | null>;
  createNotificationAttempt(attempt: NotificationAttemptRecord): Promise<void>;
  listNotificationAttempts(
    organizationId: string,
    notificationId: string,
  ): Promise<NotificationAttemptRecord[]>;
  upsertNotificationPreference(
    preference: NotificationPreferenceRecord,
  ): Promise<NotificationPreferenceRecord>;
  listNotificationPreferences(
    organizationId: string,
    patientId: string,
  ): Promise<NotificationPreferenceRecord[]>;

  /* Reports, exports, audit (Phase 7) */
  listQueueEntriesInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromDate: string;
    toDate: string;
  }): Promise<QueueEntryRecord[]>;
  createReportExportJob(job: ReportExportJobRecord): Promise<void>;
  findReportExportJob(organizationId: string, jobId: string): Promise<ReportExportJobRecord | null>;
  listReportExportJobs(organizationId: string): Promise<ReportExportJobRecord[]>;
  updateReportExportJob(
    organizationId: string,
    jobId: string,
    patch: Partial<ReportExportJobRecord>,
  ): Promise<ReportExportJobRecord | null>;

  createDataExportRequest(request: DataExportRequestRecord): Promise<void>;
  findDataExportRequest(
    organizationId: string,
    requestId: string,
  ): Promise<DataExportRequestRecord | null>;
  listDataExportRequests(organizationId: string): Promise<DataExportRequestRecord[]>;
  updateDataExportRequest(
    organizationId: string,
    requestId: string,
    patch: Partial<DataExportRequestRecord>,
  ): Promise<DataExportRequestRecord | null>;

  searchAuditLogs(input: {
    organizationId: string;
    actorUserId?: string;
    action?: string;
    entityType?: string;
    entityId?: string;
    facilityId?: string;
    fromUtc?: Date;
    toUtc?: Date;
    page: number;
    pageSize: number;
  }): Promise<{ items: AuditLogRecord[]; total: number }>;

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
