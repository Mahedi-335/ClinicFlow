import type { AuditEvent } from "../auth/store";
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
} from "./store";

/** In-memory ClinicStore for unit tests / explicit local demos.
 *  Tenant scoping is enforced by organizationId filters, mirroring
 *  RLS. Facilities/departments/rooms and booked appointments can be
 *  seeded by tests. */
export class MemoryClinicStore implements ClinicStore {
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
  }> = [];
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
  }

  async listAuditActions(organizationId: string): Promise<string[]> {
    return this.auditEvents.filter((e) => e.organizationId === organizationId).map((e) => e.action);
  }

  async findFacility(organizationId: string, facilityId: string): Promise<FacilityRef | null> {
    return (
      this.facilities.find((f) => f.organizationId === organizationId && f.id === facilityId) ??
      null
    );
  }

  async departmentInFacility(
    organizationId: string,
    facilityId: string,
    departmentId: string,
  ): Promise<boolean> {
    return this.departments.some(
      (d) =>
        d.organizationId === organizationId && d.facilityId === facilityId && d.id === departmentId,
    );
  }

  async roomInFacility(
    organizationId: string,
    facilityId: string,
    roomId: string,
    departmentId?: string | null,
  ): Promise<boolean> {
    return this.rooms.some(
      (r) =>
        r.organizationId === organizationId &&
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

  async countBookedAppointments(input: {
    organizationId: string;
    practitionerId: string;
    facilityId: string;
    serviceDate: string;
    timezone: string;
    startsAt?: string;
    endsAt?: string;
  }): Promise<number> {
    return this.bookedAppointments.filter(
      (a) =>
        a.organizationId === input.organizationId &&
        a.practitionerId === input.practitionerId &&
        a.facilityId === input.facilityId &&
        a.serviceDate === input.serviceDate &&
        !["cancelled", "no_show"].includes(a.status) &&
        (!input.startsAt || a.startsAt >= input.startsAt) &&
        (!input.endsAt || a.startsAt < input.endsAt),
    ).length;
  }
}
