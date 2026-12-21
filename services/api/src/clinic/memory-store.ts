import type { AuditEvent } from "../auth/store";
import { utcToZonedParts } from "./timezone";
import {
  ClinicStoreConflict,
  type AllergyRecord,
  type AssignmentRecord,
  type AvailabilityRecord,
  type CapacityRuleRecord,
  type ClinicStore,
  type ConditionRecord,
  type CredentialRecord,
  type ExceptionRecord,
  type FacilityRef,
  type MedicalHistoryRecord,
  type PatientContactRecord,
  type PatientDocumentRecord,
  type PatientIdentifierRecord,
  type PatientRecord,
  type PractitionerRecord,
  type AppointmentHistoryRecord,
  type AppointmentRecord,
  type QueueEntryRecord,
  type QueueRecord,
  type ReminderRecord,
  type RoomRef,
  type ClinicalNoteContentRecord,
  type ClinicalNoteRecord,
  type DiagnosticCatalogRecord,
  type DiagnosticOrderItemRecord,
  type DiagnosticOrderRecord,
  type DiagnosticResultRecord,
  type EncounterRecord,
  type NotificationRecord,
  type AuditLogRecord,
  type DataExportRequestRecord,
  type InvoiceAdjustmentRecord,
  type InvoiceItemRecord,
  type InvoiceRecord,
  type NotificationAttemptRecord,
  type NotificationFullRecord,
  type NotificationPreferenceRecord,
  type PaymentRecord,
  type RefundRecord,
  type ReportExportJobRecord,
  type ServiceCatalogRecord,
  type ObservationRecord,
  type OrganizationRef,
  type PrescriptionItemRecord,
  type PrescriptionRecord,
} from "./store";
import type { AuthStore } from "../auth/store";

/** In-memory ClinicStore for unit tests / explicit local demos.
 *  Tenant scoping is enforced by organizationId filters, mirroring
 *  RLS. Facilities/departments/rooms and booked appointments can be
 *  seeded by tests. */
export class MemoryClinicStore implements ClinicStore {
  /**
   * Phase 9 integration fix: in AUTH_STORE=memory demo mode the auth
   * store owns organizations/facilities/departments/rooms created by
   * register-organization and the facility wizard. Without sharing
   * that registry, clinic services reported "facility not found" for
   * facilities GET /facilities had just returned. PostgreSQL mode is
   * unaffected (both stores read the same tables).
   */
  constructor(private readonly authStore?: AuthStore) {}

  patients: PatientRecord[] = [];
  contacts: PatientContactRecord[] = [];
  identifiers: PatientIdentifierRecord[] = [];
  allergies: AllergyRecord[] = [];
  conditions: ConditionRecord[] = [];
  history: MedicalHistoryRecord[] = [];
  documents: PatientDocumentRecord[] = [];
  documentAccess: Array<{ organizationId: string; documentId: string; action: string }> = [];
  practitioners: PractitionerRecord[] = [];
  credentials: CredentialRecord[] = [];
  assignments: AssignmentRecord[] = [];
  availability: AvailabilityRecord[] = [];
  exceptions: ExceptionRecord[] = [];
  capacityRules: CapacityRuleRecord[] = [];
  facilities: FacilityRef[] = [];
  departments: Array<{ id: string; organizationId: string; facilityId: string }> = [];
  rooms: Array<{
    id: string;
    organizationId: string;
    facilityId: string;
    departmentId: string | null;
    name?: string;
  }> = [];
  appointments: AppointmentRecord[] = [];
  appointmentHistory: AppointmentHistoryRecord[] = [];
  queues: QueueRecord[] = [];
  queueEntries: QueueEntryRecord[] = [];
  reminders: ReminderRecord[] = [];
  organizations: OrganizationRef[] = [];
  encounters: EncounterRecord[] = [];
  observations: ObservationRecord[] = [];
  clinicalNotes: ClinicalNoteRecord[] = [];
  prescriptions: PrescriptionRecord[] = [];
  prescriptionItems: PrescriptionItemRecord[] = [];
  diagnosticCatalog: DiagnosticCatalogRecord[] = [];
  diagnosticOrders: DiagnosticOrderRecord[] = [];
  diagnosticOrderItems: DiagnosticOrderItemRecord[] = [];
  diagnosticResults: DiagnosticResultRecord[] = [];
  notifications: NotificationFullRecord[] = [];
  serviceCatalog: ServiceCatalogRecord[] = [];
  invoices: InvoiceRecord[] = [];
  invoiceItems: InvoiceItemRecord[] = [];
  invoiceAdjustments: InvoiceAdjustmentRecord[] = [];
  payments: PaymentRecord[] = [];
  refunds: RefundRecord[] = [];
  notificationAttempts: NotificationAttemptRecord[] = [];
  notificationPreferences: NotificationPreferenceRecord[] = [];
  reportExportJobs: ReportExportJobRecord[] = [];
  dataExportRequests: DataExportRequestRecord[] = [];
  auditLogRecords: AuditLogRecord[] = [];
  private invoiceSequences = new Map<string, number>();
  private auditCounter = 0;
  /** Delivery fields for reminder rows (same table in PostgreSQL). */
  private reminderDelivery = new Map<string, Partial<NotificationFullRecord>>();
  private prescriptionSequences = new Map<string, number>();
  private tokenSequences = new Map<string, number>();
  bookedAppointments: Array<{
    organizationId: string;
    practitionerId: string;
    facilityId: string;
    serviceDate: string;
    startsAt: string;
    status: string;
  }> = [];
  auditEvents: AuditEvent[] = [];
  private sequences = new Map<string, number>();

  async withTenant<T>(_organizationId: string, work: (tx: ClinicStore) => Promise<T>): Promise<T> {
    return work(this);
  }

  async audit(event: AuditEvent): Promise<void> {
    this.auditEvents.push(event);
    this.auditCounter += 1;
    this.auditLogRecords.push({
      id: `00000000-0000-4000-8000-${String(this.auditCounter).padStart(12, "0")}`,
      organizationId: event.organizationId,
      facilityId: event.facilityId ?? null,
      actorUserId: event.actorUserId ?? null,
      action: event.action,
      entityType: event.entityType,
      entityId: event.entityId ?? null,
      after: event.after ?? null,
      createdAt: new Date(),
    });
  }

  async listAuditActions(organizationId: string): Promise<string[]> {
    return this.auditEvents.filter((e) => e.organizationId === organizationId).map((e) => e.action);
  }

  async findFacility(organizationId: string, facilityId: string): Promise<FacilityRef | null> {
    const seeded =
      this.facilities.find((f) => f.organizationId === organizationId && f.id === facilityId) ??
      null;
    if (seeded) return seeded;
    const facility = await this.authStore?.findFacility(organizationId, facilityId);
    return facility
      ? {
          id: facility.id,
          organizationId: facility.organizationId,
          name: facility.name,
          timezone: facility.timezone,
          status: facility.status,
          addressLine: facility.addressLine,
          city: facility.city,
          phone: facility.phone,
        }
      : null;
  }

  async departmentInFacility(
    organizationId: string,
    facilityId: string,
    departmentId: string,
  ): Promise<boolean> {
    if (
      this.departments.some(
        (d) =>
          d.organizationId === organizationId &&
          d.facilityId === facilityId &&
          d.id === departmentId,
      )
    ) {
      return true;
    }
    const departments = (await this.authStore?.listDepartments(organizationId)) ?? [];
    return departments.some((d) => d.facilityId === facilityId && d.id === departmentId);
  }

  async roomInFacility(
    organizationId: string,
    facilityId: string,
    roomId: string,
    departmentId?: string | null,
  ): Promise<boolean> {
    if (
      this.rooms.some(
        (r) =>
          r.organizationId === organizationId &&
          r.facilityId === facilityId &&
          r.id === roomId &&
          (departmentId == null || r.departmentId === departmentId),
      )
    ) {
      return true;
    }
    const rooms = (await this.authStore?.listRooms(organizationId)) ?? [];
    return rooms.some(
      (r) =>
        r.facilityId === facilityId &&
        r.id === roomId &&
        (departmentId == null || r.departmentId === departmentId),
    );
  }

  async allocatePatientNumberValue(organizationId: string): Promise<number> {
    const next = this.sequences.get(organizationId) ?? 1;
    this.sequences.set(organizationId, next + 1);
    return next;
  }

  async createPatient(patient: PatientRecord): Promise<void> {
    if (
      this.patients.some(
        (p) =>
          p.organizationId === patient.organizationId && p.patientNumber === patient.patientNumber,
      )
    ) {
      throw new ClinicStoreConflict("patient number already exists in this organization");
    }
    this.patients.push(patient);
  }

  async findPatient(organizationId: string, patientId: string): Promise<PatientRecord | null> {
    return (
      this.patients.find((p) => p.organizationId === organizationId && p.id === patientId) ?? null
    );
  }

  async updatePatient(
    organizationId: string,
    patientId: string,
    expectedVersion: number,
    patch: Partial<PatientRecord>,
  ): Promise<PatientRecord | null> {
    const patient = await this.findPatient(organizationId, patientId);
    if (!patient || patient.version !== expectedVersion) return null;
    Object.assign(patient, patch, { version: patient.version + 1, updatedAt: new Date() });
    return patient;
  }

  async searchPatients(
    organizationId: string,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<{ items: PatientRecord[]; total: number }> {
    const q = query.trim().toLowerCase();
    const digits = query.replace(/\D/g, "");
    const identifierPatientIds = new Set(
      this.identifiers
        .filter((i) => i.organizationId === organizationId && i.identifierValue.toLowerCase() === q)
        .map((i) => i.patientId),
    );
    const matched = this.patients
      .filter((p) => p.organizationId === organizationId)
      .filter(
        (p) =>
          q === "" ||
          p.fullName.toLowerCase().includes(q) ||
          p.patientNumber.toLowerCase() === q ||
          (digits.length >= 4 && (p.phone ?? "").replace(/\D/g, "").includes(digits)) ||
          identifierPatientIds.has(p.id),
      )
      .sort((a, b) => a.fullName.localeCompare(b.fullName));
    return {
      items: matched.slice((page - 1) * pageSize, page * pageSize),
      total: matched.length,
    };
  }

  async findDuplicateCandidates(
    organizationId: string,
    input: {
      fullName: string;
      dateOfBirth: string | null;
      phones: string[];
      identifierValues: string[];
    },
  ): Promise<PatientRecord[]> {
    const phones = new Set(input.phones.map((p) => p.replace(/\D/g, "")).filter(Boolean));
    const identifierPatientIds = new Set(
      this.identifiers
        .filter(
          (i) =>
            i.organizationId === organizationId &&
            input.identifierValues.includes(i.identifierValue),
        )
        .map((i) => i.patientId),
    );
    const contactPhones = new Map<string, string[]>();
    for (const contact of this.contacts) {
      if (contact.organizationId !== organizationId) continue;
      const list = contactPhones.get(contact.patientId) ?? [];
      list.push(contact.value.replace(/\D/g, ""));
      contactPhones.set(contact.patientId, list);
    }
    return this.patients.filter((p) => {
      if (p.organizationId !== organizationId) return false;
      const patientPhones = [
        (p.phone ?? "").replace(/\D/g, ""),
        ...(contactPhones.get(p.id) ?? []),
      ].filter(Boolean);
      if (patientPhones.some((phone) => phones.has(phone))) return true;
      if (
        input.dateOfBirth &&
        p.dateOfBirth === input.dateOfBirth &&
        p.fullName.trim().toLowerCase() === input.fullName.trim().toLowerCase()
      ) {
        return true;
      }
      return identifierPatientIds.has(p.id);
    });
  }

  async createContact(contact: PatientContactRecord): Promise<void> {
    this.contacts.push(contact);
  }
  async listContacts(organizationId: string, patientId: string): Promise<PatientContactRecord[]> {
    return this.contacts.filter(
      (c) => c.organizationId === organizationId && c.patientId === patientId,
    );
  }
  async deleteContact(
    organizationId: string,
    patientId: string,
    contactId: string,
  ): Promise<boolean> {
    const before = this.contacts.length;
    this.contacts = this.contacts.filter(
      (c) =>
        !(c.organizationId === organizationId && c.patientId === patientId && c.id === contactId),
    );
    return this.contacts.length < before;
  }

  async createIdentifier(identifier: PatientIdentifierRecord): Promise<void> {
    if (
      this.identifiers.some(
        (i) =>
          i.organizationId === identifier.organizationId &&
          i.identifierType === identifier.identifierType &&
          i.identifierValue === identifier.identifierValue,
      )
    ) {
      throw new ClinicStoreConflict("identifier already registered in this organization");
    }
    this.identifiers.push(identifier);
  }
  async listIdentifiers(
    organizationId: string,
    patientId: string,
  ): Promise<PatientIdentifierRecord[]> {
    return this.identifiers.filter(
      (i) => i.organizationId === organizationId && i.patientId === patientId,
    );
  }
  async deleteIdentifier(
    organizationId: string,
    patientId: string,
    identifierId: string,
  ): Promise<boolean> {
    const before = this.identifiers.length;
    this.identifiers = this.identifiers.filter(
      (i) =>
        !(
          i.organizationId === organizationId &&
          i.patientId === patientId &&
          i.id === identifierId
        ),
    );
    return this.identifiers.length < before;
  }

  async createAllergy(allergy: AllergyRecord): Promise<void> {
    this.allergies.push(allergy);
  }
  async listAllergies(organizationId: string, patientId: string): Promise<AllergyRecord[]> {
    return this.allergies.filter(
      (a) => a.organizationId === organizationId && a.patientId === patientId,
    );
  }
  async createCondition(condition: ConditionRecord): Promise<void> {
    this.conditions.push(condition);
  }
  async listConditions(organizationId: string, patientId: string): Promise<ConditionRecord[]> {
    return this.conditions.filter(
      (c) => c.organizationId === organizationId && c.patientId === patientId,
    );
  }
  async createMedicalHistory(entry: MedicalHistoryRecord): Promise<void> {
    this.history.push(entry);
  }
  async listMedicalHistory(
    organizationId: string,
    patientId: string,
  ): Promise<MedicalHistoryRecord[]> {
    return this.history.filter(
      (h) => h.organizationId === organizationId && h.patientId === patientId,
    );
  }

  async createDocument(document: PatientDocumentRecord): Promise<void> {
    this.documents.push(document);
  }
  async listDocuments(organizationId: string, patientId: string): Promise<PatientDocumentRecord[]> {
    return this.documents.filter(
      (d) => d.organizationId === organizationId && d.patientId === patientId,
    );
  }
  async findDocument(
    organizationId: string,
    patientId: string,
    documentId: string,
  ): Promise<PatientDocumentRecord | null> {
    return (
      this.documents.find(
        (d) =>
          d.organizationId === organizationId && d.patientId === patientId && d.id === documentId,
      ) ?? null
    );
  }
  async recordDocumentAccess(input: {
    organizationId: string;
    documentId: string;
    userId: string | null;
    action: string;
    ipAddress: string | null;
  }): Promise<void> {
    this.documentAccess.push({
      organizationId: input.organizationId,
      documentId: input.documentId,
      action: input.action,
    });
  }
  async listDocumentAccessActions(organizationId: string, documentId: string): Promise<string[]> {
    return this.documentAccess
      .filter((a) => a.organizationId === organizationId && a.documentId === documentId)
      .map((a) => a.action);
  }

  async createPractitioner(practitioner: PractitionerRecord): Promise<void> {
    if (
      practitioner.registrationNumber &&
      this.practitioners.some(
        (p) =>
          p.organizationId === practitioner.organizationId &&
          p.registrationNumber === practitioner.registrationNumber,
      )
    ) {
      throw new ClinicStoreConflict("registration number already exists in this organization");
    }
    this.practitioners.push(practitioner);
  }
  async findPractitioner(
    organizationId: string,
    practitionerId: string,
  ): Promise<PractitionerRecord | null> {
    return (
      this.practitioners.find(
        (p) => p.organizationId === organizationId && p.id === practitionerId,
      ) ?? null
    );
  }
  async listPractitioners(
    organizationId: string,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<{ items: PractitionerRecord[]; total: number }> {
    const q = query.trim().toLowerCase();
    const matched = this.practitioners
      .filter((p) => p.organizationId === organizationId)
      .filter(
        (p) =>
          q === "" ||
          p.fullName.toLowerCase().includes(q) ||
          (p.specialty ?? "").toLowerCase().includes(q) ||
          (p.registrationNumber ?? "").toLowerCase() === q,
      )
      .sort((a, b) => a.fullName.localeCompare(b.fullName));
    return { items: matched.slice((page - 1) * pageSize, page * pageSize), total: matched.length };
  }
  async updatePractitioner(
    organizationId: string,
    practitionerId: string,
    expectedVersion: number,
    patch: Partial<PractitionerRecord>,
  ): Promise<PractitionerRecord | null> {
    const practitioner = await this.findPractitioner(organizationId, practitionerId);
    if (!practitioner || practitioner.version !== expectedVersion) return null;
    Object.assign(practitioner, patch, {
      version: practitioner.version + 1,
      updatedAt: new Date(),
    });
    return practitioner;
  }

  async createCredential(credential: CredentialRecord): Promise<void> {
    if (
      this.credentials.some(
        (c) =>
          c.organizationId === credential.organizationId &&
          c.practitionerId === credential.practitionerId &&
          c.credentialType === credential.credentialType &&
          c.credentialNumber === credential.credentialNumber,
      )
    ) {
      throw new ClinicStoreConflict("credential already recorded for this practitioner");
    }
    this.credentials.push(credential);
  }
  async listCredentials(
    organizationId: string,
    practitionerId: string,
  ): Promise<CredentialRecord[]> {
    return this.credentials.filter(
      (c) => c.organizationId === organizationId && c.practitionerId === practitionerId,
    );
  }
  async updateCredential(
    organizationId: string,
    practitionerId: string,
    credentialId: string,
    patch: Omit<CredentialRecord, "id" | "organizationId" | "practitionerId">,
  ): Promise<CredentialRecord | null> {
    const credential = this.credentials.find(
      (c) =>
        c.organizationId === organizationId &&
        c.practitionerId === practitionerId &&
        c.id === credentialId,
    );
    if (!credential) return null;
    if (
      this.credentials.some(
        (c) =>
          c.id !== credentialId &&
          c.organizationId === organizationId &&
          c.practitionerId === practitionerId &&
          c.credentialType === patch.credentialType &&
          c.credentialNumber === patch.credentialNumber,
      )
    ) {
      throw new ClinicStoreConflict("credential already recorded for this practitioner");
    }
    Object.assign(credential, patch);
    return credential;
  }
  async deleteCredential(
    organizationId: string,
    practitionerId: string,
    credentialId: string,
  ): Promise<boolean> {
    const before = this.credentials.length;
    this.credentials = this.credentials.filter(
      (c) =>
        !(
          c.organizationId === organizationId &&
          c.practitionerId === practitionerId &&
          c.id === credentialId
        ),
    );
    return this.credentials.length < before;
  }

  async createAssignment(assignment: AssignmentRecord): Promise<void> {
    if (
      this.assignments.some(
        (a) =>
          a.practitionerId === assignment.practitionerId && a.facilityId === assignment.facilityId,
      )
    ) {
      throw new ClinicStoreConflict("practitioner is already assigned to this facility");
    }
    this.assignments.push(assignment);
  }
  async listAssignments(
    organizationId: string,
    practitionerId: string,
  ): Promise<AssignmentRecord[]> {
    return this.assignments.filter(
      (a) => a.organizationId === organizationId && a.practitionerId === practitionerId,
    );
  }
  async findAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
  ): Promise<AssignmentRecord | null> {
    return (
      this.assignments.find(
        (a) =>
          a.organizationId === organizationId &&
          a.practitionerId === practitionerId &&
          a.id === assignmentId,
      ) ?? null
    );
  }
  async updateAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
    patch: Partial<AssignmentRecord>,
  ): Promise<AssignmentRecord | null> {
    const assignment = await this.findAssignment(organizationId, practitionerId, assignmentId);
    if (!assignment) return null;
    Object.assign(assignment, patch);
    return assignment;
  }
  async deleteAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
  ): Promise<boolean> {
    const before = this.assignments.length;
    this.assignments = this.assignments.filter(
      (a) =>
        !(
          a.organizationId === organizationId &&
          a.practitionerId === practitionerId &&
          a.id === assignmentId
        ),
    );
    return this.assignments.length < before;
  }

  async createAvailability(availability: AvailabilityRecord): Promise<void> {
    this.availability.push(availability);
  }
  async listAvailability(
    organizationId: string,
    practitionerId: string,
    facilityId?: string,
  ): Promise<AvailabilityRecord[]> {
    return this.availability.filter(
      (a) =>
        a.organizationId === organizationId &&
        a.practitionerId === practitionerId &&
        (!facilityId || a.facilityId === facilityId),
    );
  }
  async updateAvailability(
    organizationId: string,
    practitionerId: string,
    availabilityId: string,
    patch: Partial<AvailabilityRecord>,
  ): Promise<AvailabilityRecord | null> {
    const record = this.availability.find(
      (a) =>
        a.organizationId === organizationId &&
        a.practitionerId === practitionerId &&
        a.id === availabilityId,
    );
    if (!record) return null;
    Object.assign(record, patch);
    return record;
  }
  async deleteAvailability(
    organizationId: string,
    practitionerId: string,
    availabilityId: string,
  ): Promise<boolean> {
    const before = this.availability.length;
    this.availability = this.availability.filter(
      (a) =>
        !(
          a.organizationId === organizationId &&
          a.practitionerId === practitionerId &&
          a.id === availabilityId
        ),
    );
    return this.availability.length < before;
  }

  async createException(exception: ExceptionRecord): Promise<void> {
    this.exceptions.push(exception);
  }
  async listExceptions(organizationId: string, practitionerId: string): Promise<ExceptionRecord[]> {
    return this.exceptions.filter(
      (e) => e.organizationId === organizationId && e.practitionerId === practitionerId,
    );
  }
  async deleteException(
    organizationId: string,
    practitionerId: string,
    exceptionId: string,
  ): Promise<boolean> {
    const before = this.exceptions.length;
    this.exceptions = this.exceptions.filter(
      (e) =>
        !(
          e.organizationId === organizationId &&
          e.practitionerId === practitionerId &&
          e.id === exceptionId
        ),
    );
    return this.exceptions.length < before;
  }

  async upsertCapacityRule(rule: CapacityRuleRecord): Promise<CapacityRuleRecord> {
    const existing = this.capacityRules.find(
      (r) =>
        r.organizationId === rule.organizationId &&
        r.practitionerId === rule.practitionerId &&
        r.facilityId === rule.facilityId,
    );
    if (existing) {
      Object.assign(existing, rule, { id: existing.id });
      return existing;
    }
    this.capacityRules.push(rule);
    return rule;
  }
  async listCapacityRules(
    organizationId: string,
    practitionerId: string,
  ): Promise<CapacityRuleRecord[]> {
    return this.capacityRules.filter(
      (r) => r.organizationId === organizationId && r.practitionerId === practitionerId,
    );
  }

  async findRoom(organizationId: string, roomId: string): Promise<RoomRef | null> {
    const room = this.rooms.find((r) => r.organizationId === organizationId && r.id === roomId);
    return room
      ? {
          id: room.id,
          organizationId: room.organizationId,
          facilityId: room.facilityId,
          departmentId: room.departmentId,
          name: room.name ?? room.id,
        }
      : null;
  }

  private assertNoOverlap(candidate: AppointmentRecord, excludeId?: string): void {
    const active = ["requested", "confirmed", "checked_in", "in_progress"];
    if (!active.includes(candidate.status)) return;
    const clash = this.appointments.some(
      (a) =>
        a.id !== excludeId &&
        a.organizationId === candidate.organizationId &&
        a.practitionerId === candidate.practitionerId &&
        active.includes(a.status) &&
        a.startsAt < candidate.endsAt &&
        candidate.startsAt < a.endsAt,
    );
    if (clash) {
      throw new ClinicStoreConflict("practitioner already has an appointment in this time");
    }
  }

  async createAppointment(appointment: AppointmentRecord): Promise<void> {
    if (
      appointment.idempotencyKey &&
      this.appointments.some(
        (a) =>
          a.organizationId === appointment.organizationId &&
          a.idempotencyKey === appointment.idempotencyKey,
      )
    ) {
      throw new ClinicStoreConflict("idempotency key already used");
    }
    this.assertNoOverlap(appointment);
    this.appointments.push(appointment);
  }

  async findAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<AppointmentRecord | null> {
    return (
      this.appointments.find(
        (a) => a.organizationId === organizationId && a.id === appointmentId,
      ) ?? null
    );
  }

  async findAppointmentByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<AppointmentRecord | null> {
    return (
      this.appointments.find(
        (a) => a.organizationId === organizationId && a.idempotencyKey === idempotencyKey,
      ) ?? null
    );
  }

  async listAppointments(input: {
    organizationId: string;
    facilityId?: string;
    practitionerId?: string;
    patientId?: string;
    status?: string;
    fromUtc?: Date;
    toUtc?: Date;
  }): Promise<AppointmentRecord[]> {
    return this.appointments
      .filter(
        (a) =>
          a.organizationId === input.organizationId &&
          (!input.facilityId || a.facilityId === input.facilityId) &&
          (!input.practitionerId || a.practitionerId === input.practitionerId) &&
          (!input.patientId || a.patientId === input.patientId) &&
          (!input.status || a.status === input.status) &&
          (!input.fromUtc || a.endsAt > input.fromUtc) &&
          (!input.toUtc || a.startsAt < input.toUtc),
      )
      .sort((a, b) => a.startsAt.getTime() - b.startsAt.getTime());
  }

  async updateAppointment(
    organizationId: string,
    appointmentId: string,
    patch: Partial<AppointmentRecord>,
  ): Promise<AppointmentRecord | null> {
    const existing = await this.findAppointment(organizationId, appointmentId);
    if (!existing) return null;
    const merged = { ...existing, ...patch };
    this.assertNoOverlap(merged, appointmentId);
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async createAppointmentHistory(entry: AppointmentHistoryRecord): Promise<void> {
    this.appointmentHistory.push(entry);
  }

  async listAppointmentHistory(
    organizationId: string,
    appointmentId: string,
  ): Promise<AppointmentHistoryRecord[]> {
    return this.appointmentHistory.filter(
      (h) => h.organizationId === organizationId && h.appointmentId === appointmentId,
    );
  }

  async countPatientNoShows(organizationId: string, patientId: string): Promise<number> {
    return this.appointments.filter(
      (a) =>
        a.organizationId === organizationId && a.patientId === patientId && a.status === "no_show",
    ).length;
  }

  async findQueue(input: {
    organizationId: string;
    facilityId: string;
    practitionerId: string;
    serviceDate: string;
  }): Promise<QueueRecord | null> {
    return (
      this.queues.find(
        (q) =>
          q.organizationId === input.organizationId &&
          q.facilityId === input.facilityId &&
          q.practitionerId === input.practitionerId &&
          q.serviceDate === input.serviceDate,
      ) ?? null
    );
  }

  async findQueueById(organizationId: string, queueId: string): Promise<QueueRecord | null> {
    return this.queues.find((q) => q.organizationId === organizationId && q.id === queueId) ?? null;
  }

  async createQueue(queue: QueueRecord): Promise<void> {
    if (
      queue.practitionerId &&
      this.queues.some(
        (q) =>
          q.organizationId === queue.organizationId &&
          q.facilityId === queue.facilityId &&
          q.practitionerId === queue.practitionerId &&
          q.serviceDate === queue.serviceDate,
      )
    ) {
      throw new ClinicStoreConflict("queue already exists for this practitioner and day");
    }
    this.queues.push(queue);
  }

  async listQueues(input: {
    organizationId: string;
    facilityId: string;
    practitionerId?: string;
    serviceDate: string;
  }): Promise<QueueRecord[]> {
    return this.queues.filter(
      (q) =>
        q.organizationId === input.organizationId &&
        q.facilityId === input.facilityId &&
        q.serviceDate === input.serviceDate &&
        (!input.practitionerId || q.practitionerId === input.practitionerId),
    );
  }

  async allocateTokenNumber(organizationId: string, queueId: string): Promise<number> {
    const key = `${organizationId}:${queueId}`;
    const next = this.tokenSequences.get(key) ?? 1;
    this.tokenSequences.set(key, next + 1);
    return next;
  }

  async createQueueEntry(entry: QueueEntryRecord): Promise<void> {
    const active = ["waiting", "called", "serving", "skipped"];
    if (
      this.queueEntries.some(
        (e) =>
          e.queueId === entry.queueId &&
          e.serviceDate === entry.serviceDate &&
          e.tokenNumber === entry.tokenNumber,
      )
    ) {
      throw new ClinicStoreConflict("token number already used in this queue");
    }
    if (
      entry.appointmentId &&
      active.includes(entry.status) &&
      this.queueEntries.some(
        (e) =>
          e.organizationId === entry.organizationId &&
          e.appointmentId === entry.appointmentId &&
          active.includes(e.status),
      )
    ) {
      throw new ClinicStoreConflict("appointment already has an active queue entry");
    }
    this.queueEntries.push(entry);
  }

  async findQueueEntry(organizationId: string, entryId: string): Promise<QueueEntryRecord | null> {
    return (
      this.queueEntries.find((e) => e.organizationId === organizationId && e.id === entryId) ?? null
    );
  }

  async findActiveEntryForAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<QueueEntryRecord | null> {
    const active = ["waiting", "called", "serving", "skipped"];
    return (
      this.queueEntries.find(
        (e) =>
          e.organizationId === organizationId &&
          e.appointmentId === appointmentId &&
          active.includes(e.status),
      ) ?? null
    );
  }

  async listQueueEntries(organizationId: string, queueId: string): Promise<QueueEntryRecord[]> {
    return this.queueEntries
      .filter((e) => e.organizationId === organizationId && e.queueId === queueId)
      .sort((a, b) => a.tokenNumber - b.tokenNumber);
  }

  async updateQueueEntry(
    organizationId: string,
    entryId: string,
    patch: Partial<QueueEntryRecord>,
  ): Promise<QueueEntryRecord | null> {
    const existing = await this.findQueueEntry(organizationId, entryId);
    if (!existing) return null;
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async createReminder(reminder: ReminderRecord): Promise<boolean> {
    if (
      reminder.dedupeKey &&
      this.reminders.some(
        (r) => r.organizationId === reminder.organizationId && r.dedupeKey === reminder.dedupeKey,
      )
    ) {
      return false;
    }
    this.reminders.push(reminder);
    return true;
  }

  async listReminders(organizationId: string, appointmentId: string): Promise<ReminderRecord[]> {
    return this.reminders
      .filter((r) => r.organizationId === organizationId && r.appointmentId === appointmentId)
      .sort((a, b) => (a.scheduledAt?.getTime() ?? 0) - (b.scheduledAt?.getTime() ?? 0));
  }

  async cancelScheduledReminders(organizationId: string, appointmentId: string): Promise<number> {
    let cancelled = 0;
    for (const reminder of this.reminders) {
      if (
        reminder.organizationId === organizationId &&
        reminder.appointmentId === appointmentId &&
        reminder.status === "scheduled"
      ) {
        reminder.status = "cancelled";
        reminder.updatedAt = new Date();
        cancelled++;
      }
    }
    return cancelled;
  }

  /* Phase 6: consultation, prescription, diagnostics */
  async findOrganization(organizationId: string): Promise<OrganizationRef | null> {
    const seeded = this.organizations.find((o) => o.id === organizationId) ?? null;
    if (seeded) return seeded;
    const org = await this.authStore?.findOrganizationById(organizationId);
    return org
      ? {
          id: org.id,
          name: org.name,
          timezone: org.timezone,
          defaultCurrency: org.defaultCurrency,
        }
      : null;
  }

  async createEncounter(encounter: EncounterRecord): Promise<void> {
    if (
      encounter.appointmentId &&
      encounter.status === "in_progress" &&
      this.encounters.some(
        (e) =>
          e.organizationId === encounter.organizationId &&
          e.appointmentId === encounter.appointmentId &&
          e.status === "in_progress",
      )
    ) {
      throw new ClinicStoreConflict("appointment already has an active encounter");
    }
    this.encounters.push(encounter);
  }

  async findEncounter(
    organizationId: string,
    encounterId: string,
  ): Promise<EncounterRecord | null> {
    return (
      this.encounters.find((e) => e.organizationId === organizationId && e.id === encounterId) ??
      null
    );
  }

  async findActiveEncounterForAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<EncounterRecord | null> {
    return (
      this.encounters.find(
        (e) =>
          e.organizationId === organizationId &&
          e.appointmentId === appointmentId &&
          e.status === "in_progress",
      ) ?? null
    );
  }

  async listEncounters(input: {
    organizationId: string;
    patientId?: string;
    practitionerId?: string;
    facilityId?: string;
    status?: string;
    limit?: number;
  }): Promise<EncounterRecord[]> {
    return this.encounters
      .filter(
        (e) =>
          e.organizationId === input.organizationId &&
          (!input.patientId || e.patientId === input.patientId) &&
          (!input.practitionerId || e.practitionerId === input.practitionerId) &&
          (!input.facilityId || e.facilityId === input.facilityId) &&
          (!input.status || e.status === input.status),
      )
      .sort((a, b) => b.startedAt.getTime() - a.startedAt.getTime())
      .slice(0, input.limit ?? 200);
  }

  async updateEncounter(
    organizationId: string,
    encounterId: string,
    patch: Partial<EncounterRecord>,
  ): Promise<EncounterRecord | null> {
    const existing = await this.findEncounter(organizationId, encounterId);
    if (!existing) return null;
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async createObservations(observations: ObservationRecord[]): Promise<void> {
    this.observations.push(...observations);
  }

  async listObservations(
    organizationId: string,
    encounterId: string,
  ): Promise<ObservationRecord[]> {
    return this.observations
      .filter((o) => o.organizationId === organizationId && o.encounterId === encounterId)
      .sort((a, b) => a.recordedAt.getTime() - b.recordedAt.getTime());
  }

  async createClinicalNote(note: ClinicalNoteRecord): Promise<void> {
    if (
      note.status === "draft" &&
      this.clinicalNotes.some(
        (n) =>
          n.organizationId === note.organizationId &&
          n.encounterId === note.encounterId &&
          n.status === "draft",
      )
    ) {
      throw new ClinicStoreConflict("encounter already has a draft note");
    }
    this.clinicalNotes.push(note);
  }

  async findClinicalNote(
    organizationId: string,
    noteId: string,
  ): Promise<ClinicalNoteRecord | null> {
    return (
      this.clinicalNotes.find((n) => n.organizationId === organizationId && n.id === noteId) ?? null
    );
  }

  async findCurrentNote(
    organizationId: string,
    encounterId: string,
  ): Promise<ClinicalNoteRecord | null> {
    const notes = await this.listClinicalNotes(organizationId, encounterId);
    return (
      notes.find((n) => n.status === "draft") ??
      notes.filter((n) => n.status === "final").sort((a, b) => b.noteVersion - a.noteVersion)[0] ??
      null
    );
  }

  async listClinicalNotes(
    organizationId: string,
    encounterId: string,
  ): Promise<ClinicalNoteRecord[]> {
    return this.clinicalNotes
      .filter((n) => n.organizationId === organizationId && n.encounterId === encounterId)
      .sort(
        (a, b) => a.noteVersion - b.noteVersion || a.createdAt.getTime() - b.createdAt.getTime(),
      );
  }

  async updateClinicalNoteDraft(
    organizationId: string,
    noteId: string,
    expectedVersion: number,
    content: ClinicalNoteContentRecord,
  ): Promise<ClinicalNoteRecord | null> {
    const existing = await this.findClinicalNote(organizationId, noteId);
    if (!existing || existing.status !== "draft" || existing.version !== expectedVersion) {
      return null;
    }
    existing.content = content;
    existing.version += 1;
    existing.updatedAt = new Date();
    return existing;
  }

  async updateClinicalNote(
    organizationId: string,
    noteId: string,
    patch: Partial<ClinicalNoteRecord>,
  ): Promise<ClinicalNoteRecord | null> {
    const existing = await this.findClinicalNote(organizationId, noteId);
    if (!existing) return null;
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async allocatePrescriptionNumberValue(organizationId: string): Promise<number> {
    const next = this.prescriptionSequences.get(organizationId) ?? 1;
    this.prescriptionSequences.set(organizationId, next + 1);
    return next;
  }

  async createPrescription(
    prescription: PrescriptionRecord,
    items: PrescriptionItemRecord[],
  ): Promise<void> {
    if (
      prescription.prescriptionNumber &&
      this.prescriptions.some(
        (r) =>
          r.organizationId === prescription.organizationId &&
          r.prescriptionNumber === prescription.prescriptionNumber &&
          r.prescriptionVersion === prescription.prescriptionVersion,
      )
    ) {
      throw new ClinicStoreConflict("prescription number version already exists");
    }
    this.prescriptions.push(prescription);
    this.prescriptionItems.push(...items);
  }

  async findPrescription(
    organizationId: string,
    prescriptionId: string,
  ): Promise<PrescriptionRecord | null> {
    return (
      this.prescriptions.find(
        (r) => r.organizationId === organizationId && r.id === prescriptionId,
      ) ?? null
    );
  }

  async listPrescriptions(input: {
    organizationId: string;
    patientId?: string;
    encounterId?: string;
    status?: string;
  }): Promise<PrescriptionRecord[]> {
    return this.prescriptions
      .filter(
        (r) =>
          r.organizationId === input.organizationId &&
          (!input.patientId || r.patientId === input.patientId) &&
          (!input.encounterId || r.encounterId === input.encounterId) &&
          (!input.status || r.status === input.status),
      )
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
  }

  async listPrescriptionItems(
    organizationId: string,
    prescriptionId: string,
  ): Promise<PrescriptionItemRecord[]> {
    return this.prescriptionItems
      .filter((i) => i.organizationId === organizationId && i.prescriptionId === prescriptionId)
      .sort((a, b) => a.sortOrder - b.sortOrder);
  }

  async updatePrescriptionDraft(
    organizationId: string,
    prescriptionId: string,
    expectedVersion: number,
    patch: Partial<PrescriptionRecord>,
    items: PrescriptionItemRecord[] | null,
  ): Promise<PrescriptionRecord | null> {
    const existing = await this.findPrescription(organizationId, prescriptionId);
    if (!existing || existing.status !== "draft" || existing.version !== expectedVersion) {
      return null;
    }
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    if (items) {
      this.prescriptionItems = this.prescriptionItems.filter(
        (i) => !(i.organizationId === organizationId && i.prescriptionId === prescriptionId),
      );
      this.prescriptionItems.push(...items);
    }
    return existing;
  }

  async updatePrescription(
    organizationId: string,
    prescriptionId: string,
    patch: Partial<PrescriptionRecord>,
  ): Promise<PrescriptionRecord | null> {
    const existing = await this.findPrescription(organizationId, prescriptionId);
    if (!existing) return null;
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async listPrescriptionVersions(
    organizationId: string,
    prescriptionNumber: string,
  ): Promise<PrescriptionRecord[]> {
    return this.prescriptions
      .filter(
        (r) => r.organizationId === organizationId && r.prescriptionNumber === prescriptionNumber,
      )
      .sort((a, b) => a.prescriptionVersion - b.prescriptionVersion);
  }

  async createDiagnosticCatalogItem(item: DiagnosticCatalogRecord): Promise<void> {
    if (
      this.diagnosticCatalog.some(
        (c) => c.organizationId === item.organizationId && c.code === item.code,
      )
    ) {
      throw new ClinicStoreConflict("diagnostic catalog code already exists");
    }
    this.diagnosticCatalog.push(item);
  }

  async findDiagnosticCatalogItem(
    organizationId: string,
    catalogItemId: string,
  ): Promise<DiagnosticCatalogRecord | null> {
    return (
      this.diagnosticCatalog.find(
        (c) => c.organizationId === organizationId && c.id === catalogItemId,
      ) ?? null
    );
  }

  async listDiagnosticCatalogItems(input: {
    organizationId: string;
    query?: string;
    status?: string;
  }): Promise<DiagnosticCatalogRecord[]> {
    const query = input.query?.toLowerCase();
    return this.diagnosticCatalog
      .filter(
        (c) =>
          c.organizationId === input.organizationId &&
          (!input.status || c.status === input.status) &&
          (!query ||
            c.code.toLowerCase().includes(query) ||
            c.name.toLowerCase().includes(query) ||
            (c.category ?? "").toLowerCase().includes(query)),
      )
      .sort((a, b) => a.code.localeCompare(b.code));
  }

  async updateDiagnosticCatalogItem(
    organizationId: string,
    catalogItemId: string,
    patch: Partial<DiagnosticCatalogRecord>,
  ): Promise<DiagnosticCatalogRecord | null> {
    const existing = await this.findDiagnosticCatalogItem(organizationId, catalogItemId);
    if (!existing) return null;
    Object.assign(existing, patch, { updatedAt: new Date() });
    return existing;
  }

  async createDiagnosticOrder(
    order: DiagnosticOrderRecord,
    items: DiagnosticOrderItemRecord[],
  ): Promise<void> {
    this.diagnosticOrders.push(order);
    this.diagnosticOrderItems.push(...items);
  }

  async findDiagnosticOrder(
    organizationId: string,
    orderId: string,
  ): Promise<DiagnosticOrderRecord | null> {
    return (
      this.diagnosticOrders.find((o) => o.organizationId === organizationId && o.id === orderId) ??
      null
    );
  }

  async listDiagnosticOrders(input: {
    organizationId: string;
    patientId?: string;
    encounterId?: string;
    facilityId?: string;
    status?: string;
  }): Promise<DiagnosticOrderRecord[]> {
    return this.diagnosticOrders
      .filter(
        (o) =>
          o.organizationId === input.organizationId &&
          (!input.patientId || o.patientId === input.patientId) &&
          (!input.encounterId || o.encounterId === input.encounterId) &&
          (!input.facilityId || o.facilityId === input.facilityId) &&
          (!input.status || o.status === input.status),
      )
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
  }

  async updateDiagnosticOrder(
    organizationId: string,
    orderId: string,
    patch: Partial<DiagnosticOrderRecord>,
  ): Promise<DiagnosticOrderRecord | null> {
    const existing = await this.findDiagnosticOrder(organizationId, orderId);
    if (!existing) return null;
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async listDiagnosticOrderItems(
    organizationId: string,
    orderId: string,
  ): Promise<DiagnosticOrderItemRecord[]> {
    return this.diagnosticOrderItems.filter(
      (i) => i.organizationId === organizationId && i.orderId === orderId,
    );
  }

  async findDiagnosticOrderItem(
    organizationId: string,
    itemId: string,
  ): Promise<DiagnosticOrderItemRecord | null> {
    return (
      this.diagnosticOrderItems.find(
        (i) => i.organizationId === organizationId && i.id === itemId,
      ) ?? null
    );
  }

  async updateDiagnosticOrderItem(
    organizationId: string,
    itemId: string,
    patch: Partial<DiagnosticOrderItemRecord>,
  ): Promise<DiagnosticOrderItemRecord | null> {
    const existing = await this.findDiagnosticOrderItem(organizationId, itemId);
    if (!existing) return null;
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async createDiagnosticResult(result: DiagnosticResultRecord): Promise<void> {
    this.diagnosticResults.push(result);
  }

  async findDiagnosticResult(
    organizationId: string,
    resultId: string,
  ): Promise<DiagnosticResultRecord | null> {
    return (
      this.diagnosticResults.find(
        (r) => r.organizationId === organizationId && r.id === resultId,
      ) ?? null
    );
  }

  async findCurrentResultForItem(
    organizationId: string,
    orderItemId: string,
  ): Promise<DiagnosticResultRecord | null> {
    const results = await this.listDiagnosticResults(organizationId, orderItemId);
    return (
      results
        .filter((r) => r.resultStatus === "entered" || r.resultStatus === "authorized")
        .sort((a, b) => b.resultVersion - a.resultVersion)[0] ?? null
    );
  }

  async listDiagnosticResults(
    organizationId: string,
    orderItemId: string,
  ): Promise<DiagnosticResultRecord[]> {
    return this.diagnosticResults
      .filter((r) => r.organizationId === organizationId && r.orderItemId === orderItemId)
      .sort((a, b) => a.resultVersion - b.resultVersion);
  }

  async updateDiagnosticResult(
    organizationId: string,
    resultId: string,
    patch: Partial<DiagnosticResultRecord>,
  ): Promise<DiagnosticResultRecord | null> {
    const existing = await this.findDiagnosticResult(organizationId, resultId);
    if (!existing) return null;
    Object.assign(existing, patch, { version: existing.version + 1, updatedAt: new Date() });
    return existing;
  }

  async createNotification(notification: NotificationRecord): Promise<boolean> {
    if (
      notification.dedupeKey &&
      (this.notifications.some(
        (n) =>
          n.organizationId === notification.organizationId &&
          n.dedupeKey === notification.dedupeKey,
      ) ||
        this.reminders.some(
          (r) =>
            r.organizationId === notification.organizationId &&
            r.dedupeKey === notification.dedupeKey,
        ))
    ) {
      return false;
    }
    this.notifications.push({
      ...notification,
      appointmentId: null,
      attemptCount: 0,
      maxAttempts: 5,
      nextAttemptAt: null,
      lastAttemptAt: null,
      deliveredAt: null,
      failureReason: null,
      recipientAddress: null,
      critical: notification.templateCode === "diagnostic_result_critical",
      sentAt: null,
      readAt: null,
      readByUserId: null,
      updatedAt: notification.createdAt,
    });
    return true;
  }

  async listNotifications(
    organizationId: string,
    templateCode?: string,
  ): Promise<NotificationRecord[]> {
    return this.notifications.filter(
      (n) =>
        n.organizationId === organizationId && (!templateCode || n.templateCode === templateCode),
    );
  }

  /* Billing (Phase 7) --------------------------------------------- */

  async createServiceCatalogItem(item: ServiceCatalogRecord): Promise<void> {
    if (
      this.serviceCatalog.some(
        (i) => i.organizationId === item.organizationId && i.code === item.code,
      )
    ) {
      throw new ClinicStoreConflict("service code already exists");
    }
    this.serviceCatalog.push(item);
  }

  async findServiceCatalogItem(
    organizationId: string,
    itemId: string,
  ): Promise<ServiceCatalogRecord | null> {
    return (
      this.serviceCatalog.find((i) => i.organizationId === organizationId && i.id === itemId) ??
      null
    );
  }

  async listServiceCatalogItems(input: {
    organizationId: string;
    facilityId?: string;
    category?: string;
    status?: string;
    query?: string;
  }): Promise<ServiceCatalogRecord[]> {
    const query = input.query?.toLowerCase();
    return this.serviceCatalog.filter(
      (i) =>
        i.organizationId === input.organizationId &&
        (!input.facilityId || i.facilityId === null || i.facilityId === input.facilityId) &&
        (!input.category || i.category === input.category) &&
        (!input.status || i.status === input.status) &&
        (!query || i.name.toLowerCase().includes(query) || i.code.toLowerCase().includes(query)),
    );
  }

  async updateServiceCatalogItem(
    organizationId: string,
    itemId: string,
    expectedVersion: number,
    patch: Partial<ServiceCatalogRecord>,
  ): Promise<ServiceCatalogRecord | null> {
    const item = await this.findServiceCatalogItem(organizationId, itemId);
    if (!item || item.version !== expectedVersion) return null;
    Object.assign(item, patch, { version: item.version + 1, updatedAt: new Date() });
    return item;
  }

  async allocateInvoiceNumberValue(organizationId: string): Promise<number> {
    const next = (this.invoiceSequences.get(organizationId) ?? 0) + 1;
    this.invoiceSequences.set(organizationId, next);
    return next;
  }

  async createInvoice(invoice: InvoiceRecord, items: InvoiceItemRecord[]): Promise<void> {
    for (const item of items) {
      if (
        item.sourceId &&
        this.invoiceItems.some(
          (i) =>
            i.organizationId === item.organizationId &&
            i.sourceType === item.sourceType &&
            i.sourceId === item.sourceId,
        )
      ) {
        throw new ClinicStoreConflict("charge already billed");
      }
    }
    this.invoices.push(invoice);
    this.invoiceItems.push(...items);
  }

  async findInvoice(organizationId: string, invoiceId: string): Promise<InvoiceRecord | null> {
    return (
      this.invoices.find((i) => i.organizationId === organizationId && i.id === invoiceId) ?? null
    );
  }

  async listInvoices(input: {
    organizationId: string;
    facilityId?: string;
    patientId?: string;
    status?: string;
    page: number;
    pageSize: number;
  }): Promise<{ items: InvoiceRecord[]; total: number }> {
    const all = this.invoices
      .filter(
        (i) =>
          i.organizationId === input.organizationId &&
          (!input.facilityId || i.facilityId === input.facilityId) &&
          (!input.patientId || i.patientId === input.patientId) &&
          (!input.status || i.status === input.status),
      )
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
    const start = (input.page - 1) * input.pageSize;
    return { items: all.slice(start, start + input.pageSize), total: all.length };
  }

  async listInvoicesInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<InvoiceRecord[]> {
    return this.invoices.filter(
      (i) =>
        i.organizationId === input.organizationId &&
        (!input.facilityId || i.facilityId === input.facilityId) &&
        i.createdAt >= input.fromUtc &&
        i.createdAt < input.toUtc,
    );
  }

  async listInvoiceItems(organizationId: string, invoiceId: string): Promise<InvoiceItemRecord[]> {
    return this.invoiceItems
      .filter((i) => i.organizationId === organizationId && i.invoiceId === invoiceId)
      .sort((a, b) => a.sortOrder - b.sortOrder);
  }

  async updateInvoiceDraft(
    organizationId: string,
    invoiceId: string,
    expectedVersion: number,
    patch: Partial<InvoiceRecord>,
    items: InvoiceItemRecord[] | null,
  ): Promise<InvoiceRecord | null> {
    const invoice = await this.findInvoice(organizationId, invoiceId);
    if (!invoice || invoice.status !== "draft" || invoice.version !== expectedVersion) {
      return null;
    }
    if (items) {
      for (const item of items) {
        if (
          item.sourceId &&
          this.invoiceItems.some(
            (i) =>
              i.invoiceId !== invoiceId &&
              i.organizationId === item.organizationId &&
              i.sourceType === item.sourceType &&
              i.sourceId === item.sourceId,
          )
        ) {
          throw new ClinicStoreConflict("charge already billed");
        }
      }
      this.invoiceItems = this.invoiceItems.filter((i) => i.invoiceId !== invoiceId);
      this.invoiceItems.push(...items);
    }
    Object.assign(invoice, patch, { version: invoice.version + 1, updatedAt: new Date() });
    return invoice;
  }

  async updateInvoice(
    organizationId: string,
    invoiceId: string,
    patch: Partial<InvoiceRecord>,
  ): Promise<InvoiceRecord | null> {
    const invoice = await this.findInvoice(organizationId, invoiceId);
    if (!invoice) return null;
    Object.assign(invoice, patch, { version: invoice.version + 1, updatedAt: new Date() });
    return invoice;
  }

  async clearInvoiceItemSources(organizationId: string, invoiceId: string): Promise<void> {
    for (const item of this.invoiceItems) {
      if (item.organizationId === organizationId && item.invoiceId === invoiceId) {
        item.sourceType = null;
        item.sourceId = null;
      }
    }
  }

  async findInvoiceItemBySource(
    organizationId: string,
    sourceType: string,
    sourceId: string,
  ): Promise<InvoiceItemRecord | null> {
    return (
      this.invoiceItems.find(
        (i) =>
          i.organizationId === organizationId &&
          i.sourceType === sourceType &&
          i.sourceId === sourceId,
      ) ?? null
    );
  }

  async createInvoiceAdjustment(adjustment: InvoiceAdjustmentRecord): Promise<void> {
    this.invoiceAdjustments.push(adjustment);
  }

  async listInvoiceAdjustments(
    organizationId: string,
    invoiceId: string,
  ): Promise<InvoiceAdjustmentRecord[]> {
    return this.invoiceAdjustments.filter(
      (a) => a.organizationId === organizationId && a.invoiceId === invoiceId,
    );
  }

  async createPayment(payment: PaymentRecord): Promise<void> {
    if (
      payment.idempotencyKey &&
      this.payments.some(
        (p) =>
          p.organizationId === payment.organizationId &&
          p.idempotencyKey === payment.idempotencyKey,
      )
    ) {
      throw new ClinicStoreConflict("payment already recorded");
    }
    this.payments.push(payment);
  }

  async findPaymentByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<PaymentRecord | null> {
    return (
      this.payments.find(
        (p) => p.organizationId === organizationId && p.idempotencyKey === idempotencyKey,
      ) ?? null
    );
  }

  async listPayments(organizationId: string, invoiceId: string): Promise<PaymentRecord[]> {
    return this.payments
      .filter((p) => p.organizationId === organizationId && p.invoiceId === invoiceId)
      .sort((a, b) => a.receivedAt.getTime() - b.receivedAt.getTime());
  }

  async listPaymentsInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<PaymentRecord[]> {
    return this.payments.filter(
      (p) =>
        p.organizationId === input.organizationId &&
        (!input.facilityId || p.facilityId === input.facilityId) &&
        p.receivedAt >= input.fromUtc &&
        p.receivedAt < input.toUtc,
    );
  }

  async createRefund(refund: RefundRecord): Promise<void> {
    if (
      refund.idempotencyKey &&
      this.refunds.some(
        (r) =>
          r.organizationId === refund.organizationId && r.idempotencyKey === refund.idempotencyKey,
      )
    ) {
      throw new ClinicStoreConflict("refund already requested");
    }
    this.refunds.push(refund);
  }

  async findRefund(organizationId: string, refundId: string): Promise<RefundRecord | null> {
    return (
      this.refunds.find((r) => r.organizationId === organizationId && r.id === refundId) ?? null
    );
  }

  async findRefundByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<RefundRecord | null> {
    return (
      this.refunds.find(
        (r) => r.organizationId === organizationId && r.idempotencyKey === idempotencyKey,
      ) ?? null
    );
  }

  async listRefunds(organizationId: string, invoiceId: string): Promise<RefundRecord[]> {
    return this.refunds
      .filter((r) => r.organizationId === organizationId && r.invoiceId === invoiceId)
      .sort((a, b) => a.requestedAt.getTime() - b.requestedAt.getTime());
  }

  async listRefundsInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<RefundRecord[]> {
    return this.refunds.filter(
      (r) =>
        r.organizationId === input.organizationId &&
        (!input.facilityId || r.facilityId === input.facilityId) &&
        (r.refundedAt ?? r.createdAt) >= input.fromUtc &&
        (r.refundedAt ?? r.createdAt) < input.toUtc,
    );
  }

  async updateRefund(
    organizationId: string,
    refundId: string,
    patch: Partial<RefundRecord>,
  ): Promise<RefundRecord | null> {
    const refund = await this.findRefund(organizationId, refundId);
    if (!refund) return null;
    Object.assign(refund, patch, { version: refund.version + 1, updatedAt: new Date() });
    return refund;
  }

  /* Notifications delivery (Phase 7) ------------------------------ */

  private reminderAsNotification(reminder: ReminderRecord): NotificationFullRecord {
    const extra = this.reminderDelivery.get(reminder.id) ?? {};
    return {
      id: reminder.id,
      organizationId: reminder.organizationId,
      facilityId: reminder.facilityId,
      recipientUserId: null,
      patientId: reminder.patientId,
      appointmentId: reminder.appointmentId,
      channel: reminder.channel,
      status: reminder.status,
      templateCode: reminder.templateCode,
      title: reminder.title,
      body: reminder.body,
      payload: { appointmentId: reminder.appointmentId },
      scheduledAt: reminder.scheduledAt,
      dedupeKey: reminder.dedupeKey,
      attemptCount: 0,
      maxAttempts: 5,
      nextAttemptAt: null,
      lastAttemptAt: null,
      deliveredAt: null,
      failureReason: null,
      recipientAddress: null,
      critical: false,
      sentAt: null,
      readAt: null,
      readByUserId: null,
      createdAt: reminder.createdAt,
      updatedAt: reminder.updatedAt,
      ...extra,
    };
  }

  private allNotifications(organizationId: string): NotificationFullRecord[] {
    return [
      ...this.notifications.filter((n) => n.organizationId === organizationId),
      ...this.reminders
        .filter((r) => r.organizationId === organizationId)
        .map((r) => this.reminderAsNotification(r)),
    ].sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
  }

  async createNotificationFull(notification: NotificationFullRecord): Promise<boolean> {
    if (
      notification.dedupeKey &&
      this.allNotifications(notification.organizationId).some(
        (n) => n.dedupeKey === notification.dedupeKey,
      )
    ) {
      return false;
    }
    this.notifications.push(notification);
    return true;
  }

  async findNotification(
    organizationId: string,
    notificationId: string,
  ): Promise<NotificationFullRecord | null> {
    return this.allNotifications(organizationId).find((n) => n.id === notificationId) ?? null;
  }

  async listNotificationsFull(input: {
    organizationId: string;
    facilityId?: string;
    patientId?: string;
    channel?: string;
    status?: string;
    templateCode?: string;
    page: number;
    pageSize: number;
  }): Promise<{ items: NotificationFullRecord[]; total: number }> {
    const all = this.allNotifications(input.organizationId).filter(
      (n) =>
        (!input.facilityId || n.facilityId === input.facilityId) &&
        (!input.patientId || n.patientId === input.patientId) &&
        (!input.channel || n.channel === input.channel) &&
        (!input.status || n.status === input.status) &&
        (!input.templateCode || n.templateCode === input.templateCode),
    );
    const start = (input.page - 1) * input.pageSize;
    return { items: all.slice(start, start + input.pageSize), total: all.length };
  }

  async listDueNotifications(
    organizationId: string,
    asOf: Date,
    limit: number,
  ): Promise<NotificationFullRecord[]> {
    return this.allNotifications(organizationId)
      .filter((n) => {
        if (n.status === "scheduled" || n.status === "pending") {
          return !n.scheduledAt || n.scheduledAt <= asOf;
        }
        if (n.status === "failed") {
          return n.nextAttemptAt !== null && n.nextAttemptAt <= asOf;
        }
        return false;
      })
      .sort(
        (a, b) =>
          (a.scheduledAt ?? a.createdAt).getTime() - (b.scheduledAt ?? b.createdAt).getTime(),
      )
      .slice(0, limit);
  }

  async updateNotification(
    organizationId: string,
    notificationId: string,
    patch: Partial<NotificationFullRecord>,
  ): Promise<NotificationFullRecord | null> {
    const direct = this.notifications.find(
      (n) => n.organizationId === organizationId && n.id === notificationId,
    );
    if (direct) {
      Object.assign(direct, patch, { updatedAt: new Date() });
      return direct;
    }
    const reminder = this.reminders.find(
      (r) => r.organizationId === organizationId && r.id === notificationId,
    );
    if (!reminder) return null;
    if (patch.status) reminder.status = patch.status;
    if (patch.scheduledAt !== undefined) reminder.scheduledAt = patch.scheduledAt;
    reminder.updatedAt = new Date();
    this.reminderDelivery.set(notificationId, {
      ...(this.reminderDelivery.get(notificationId) ?? {}),
      ...patch,
      updatedAt: new Date(),
    });
    return this.reminderAsNotification(reminder);
  }

  async createNotificationAttempt(attempt: NotificationAttemptRecord): Promise<void> {
    this.notificationAttempts.push(attempt);
  }

  async listNotificationAttempts(
    organizationId: string,
    notificationId: string,
  ): Promise<NotificationAttemptRecord[]> {
    return this.notificationAttempts
      .filter((a) => a.organizationId === organizationId && a.notificationId === notificationId)
      .sort((a, b) => a.attemptNumber - b.attemptNumber);
  }

  async upsertNotificationPreference(
    preference: NotificationPreferenceRecord,
  ): Promise<NotificationPreferenceRecord> {
    const existing = this.notificationPreferences.find(
      (p) =>
        p.organizationId === preference.organizationId &&
        p.patientId === preference.patientId &&
        p.channel === preference.channel,
    );
    if (existing) {
      existing.optedOut = preference.optedOut;
      existing.updatedByUserId = preference.updatedByUserId;
      existing.updatedAt = new Date();
      return existing;
    }
    this.notificationPreferences.push(preference);
    return preference;
  }

  async listNotificationPreferences(
    organizationId: string,
    patientId: string,
  ): Promise<NotificationPreferenceRecord[]> {
    return this.notificationPreferences.filter(
      (p) => p.organizationId === organizationId && p.patientId === patientId,
    );
  }

  /* Reports, exports, audit (Phase 7) ---------------------------- */

  async listQueueEntriesInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromDate: string;
    toDate: string;
  }): Promise<QueueEntryRecord[]> {
    return this.queueEntries.filter(
      (e) =>
        e.organizationId === input.organizationId &&
        (!input.facilityId || e.facilityId === input.facilityId) &&
        e.serviceDate >= input.fromDate &&
        e.serviceDate <= input.toDate,
    );
  }

  async createReportExportJob(job: ReportExportJobRecord): Promise<void> {
    this.reportExportJobs.push(job);
  }

  async findReportExportJob(
    organizationId: string,
    jobId: string,
  ): Promise<ReportExportJobRecord | null> {
    return (
      this.reportExportJobs.find((j) => j.organizationId === organizationId && j.id === jobId) ??
      null
    );
  }

  async listReportExportJobs(organizationId: string): Promise<ReportExportJobRecord[]> {
    return this.reportExportJobs
      .filter((j) => j.organizationId === organizationId)
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
  }

  async updateReportExportJob(
    organizationId: string,
    jobId: string,
    patch: Partial<ReportExportJobRecord>,
  ): Promise<ReportExportJobRecord | null> {
    const job = await this.findReportExportJob(organizationId, jobId);
    if (!job) return null;
    Object.assign(job, patch);
    return job;
  }

  async createDataExportRequest(request: DataExportRequestRecord): Promise<void> {
    this.dataExportRequests.push(request);
  }

  async findDataExportRequest(
    organizationId: string,
    requestId: string,
  ): Promise<DataExportRequestRecord | null> {
    return (
      this.dataExportRequests.find(
        (r) => r.organizationId === organizationId && r.id === requestId,
      ) ?? null
    );
  }

  async listDataExportRequests(organizationId: string): Promise<DataExportRequestRecord[]> {
    return this.dataExportRequests
      .filter((r) => r.organizationId === organizationId)
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
  }

  async updateDataExportRequest(
    organizationId: string,
    requestId: string,
    patch: Partial<DataExportRequestRecord>,
  ): Promise<DataExportRequestRecord | null> {
    const request = await this.findDataExportRequest(organizationId, requestId);
    if (!request) return null;
    Object.assign(request, patch, { updatedAt: new Date() });
    return request;
  }

  async searchAuditLogs(input: {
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
  }): Promise<{ items: AuditLogRecord[]; total: number }> {
    const all = this.auditLogRecords
      .filter(
        (a) =>
          a.organizationId === input.organizationId &&
          (!input.actorUserId || a.actorUserId === input.actorUserId) &&
          (!input.action || a.action.includes(input.action)) &&
          (!input.entityType || a.entityType === input.entityType) &&
          (!input.entityId || a.entityId === input.entityId) &&
          (!input.facilityId || a.facilityId === input.facilityId) &&
          (!input.fromUtc || a.createdAt >= input.fromUtc) &&
          (!input.toUtc || a.createdAt < input.toUtc),
      )
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
    const start = (input.page - 1) * input.pageSize;
    return { items: all.slice(start, start + input.pageSize), total: all.length };
  }

  async countBookedAppointments(input: {
    organizationId: string;
    practitionerId: string;
    facilityId: string;
    serviceDate: string;
    timezone: string;
    startsAt?: string;
    endsAt?: string;
  }): Promise<number> {
    const seeded = this.bookedAppointments.filter(
      (a) =>
        a.organizationId === input.organizationId &&
        a.practitionerId === input.practitionerId &&
        a.facilityId === input.facilityId &&
        a.serviceDate === input.serviceDate &&
        !["cancelled", "no_show"].includes(a.status) &&
        (!input.startsAt || a.startsAt >= input.startsAt) &&
        (!input.endsAt || a.startsAt < input.endsAt),
    ).length;
    const real = this.appointments.filter((a) => {
      if (
        a.organizationId !== input.organizationId ||
        a.practitionerId !== input.practitionerId ||
        a.facilityId !== input.facilityId ||
        ["cancelled", "no_show"].includes(a.status)
      ) {
        return false;
      }
      const local = utcToZonedParts(a.startsAt, input.timezone);
      return (
        local.date === input.serviceDate &&
        (!input.startsAt || local.time >= input.startsAt.slice(0, 5)) &&
        (!input.endsAt || local.time < input.endsAt.slice(0, 5))
      );
    }).length;
    return seeded + real;
  }
}
