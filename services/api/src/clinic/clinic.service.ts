import { createHash, randomUUID } from "node:crypto";
import {
  MAX_DOCUMENT_BYTES,
  type AllergyInput,
  type AvailabilityInput,
  type AvailabilitySlotsQuery,
  type CapacityRuleInput,
  type ConditionInput,
  type MedicalHistoryInput,
  type PatientContactInput,
  type PatientCreateInput,
  type PatientDocumentUploadInput,
  type PatientIdentifierInput,
  type PatientUpdateInput,
  type PractitionerAssignmentInput,
  type PractitionerCreateInput,
  type PractitionerCredentialInput,
  type PractitionerExceptionInput,
  type PractitionerUpdateInput,
} from "@clinicflow/shared";
import {
  principalHasPermissionInScope,
  type Principal,
  type RequestMeta,
} from "../auth/auth.service";
import { StorageUnavailableError, type DocumentStorage } from "./storage";
import {
  ClinicStoreConflict,
  type AvailabilityRecord,
  type CapacityRuleRecord,
  type ClinicStore,
  type ExceptionRecord,
  type PatientRecord,
  type PractitionerRecord,
} from "./store";

export class ClinicError extends Error {
  constructor(
    readonly statusCode: number,
    message: string,
    readonly details?: Record<string, unknown>,
  ) {
    super(message);
  }
}

/**
 * Magic-byte check for patient document uploads (Phase 10 review):
 * the declared MIME type is client input, so the bytes themselves
 * must match one of the allowed formats before storage.
 */
export function sniffDocumentMime(bytes: Buffer): string | null {
  if (bytes.length >= 5 && bytes.subarray(0, 5).toString("latin1") === "%PDF-") {
    return "application/pdf";
  }
  if (
    bytes.length >= 8 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47
  ) {
    return "image/png";
  }
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return "image/jpeg";
  }
  if (
    bytes.length >= 12 &&
    bytes.subarray(0, 4).toString("latin1") === "RIFF" &&
    bytes.subarray(8, 12).toString("latin1") === "WEBP"
  ) {
    return "image/webp";
  }
  return null;
}

export function formatPatientNumber(value: number): string {
  return `P-${String(value).padStart(6, "0")}`;
}

export function normalizePhone(phone: string | null | undefined): string {
  return (phone ?? "").replace(/\D/g, "");
}

/** Why a candidate matched, for the duplicate warning UI. */
export function duplicateReasons(
  input: { fullName: string; dateOfBirth: string | null; phones: string[] },
  candidate: PatientRecord,
): string[] {
  const reasons: string[] = [];
  const phones = new Set(input.phones.map(normalizePhone).filter(Boolean));
  if (candidate.phone && phones.has(normalizePhone(candidate.phone))) {
    reasons.push("same_phone");
  }
  if (
    input.dateOfBirth &&
    candidate.dateOfBirth === input.dateOfBirth &&
    candidate.fullName.trim().toLowerCase() === input.fullName.trim().toLowerCase()
  ) {
    reasons.push("same_name_and_date_of_birth");
  }
  return reasons;
}

export function minutesOf(time: string): number {
  const [hours, minutes] = time.split(":").map(Number);
  return hours * 60 + minutes;
}

export function timeOf(minutes: number): string {
  const hours = Math.floor(minutes / 60);
  const mins = minutes % 60;
  return `${String(hours).padStart(2, "0")}:${String(mins).padStart(2, "0")}`;
}

/** Slot start times for one weekly-availability session. */
export function generateSlotStarts(
  startsAt: string,
  endsAt: string,
  slotMinutes: number,
): string[] {
  const starts: string[] = [];
  for (
    let cursor = minutesOf(startsAt);
    cursor + slotMinutes <= minutesOf(endsAt);
    cursor += slotMinutes
  ) {
    starts.push(timeOf(cursor));
  }
  return starts;
}

export interface DaySession {
  date: string;
  facilityId: string;
  startsAt: string;
  endsAt: string;
  slotMinutes: number;
  slots: string[];
  capacity: number;
  booked: number;
  capacityRemaining: number;
  blockedBy: string | null;
}

/**
 * Pure availability computation for one date: weekly sessions minus
 * leave/holiday/exception overlaps, plus extra sessions, with
 * capacity = min(slot count, session max, rule maxPerSession,
 * rule maxPerDay - bookedThatDay). Booked counts are injected.
 */
export function computeDaySessions(input: {
  date: string;
  facilityId: string;
  weekly: AvailabilityRecord[];
  exceptions: ExceptionRecord[];
  capacityRule: CapacityRuleRecord | null;
  bookedInWindow: (startsAt: string, endsAt: string) => number;
  bookedThatDay: number;
}): DaySession[] {
  const dayOfWeek = new Date(`${input.date}T00:00:00Z`).getUTCDay();
  const sessions: Array<{
    startsAt: string;
    endsAt: string;
    slotMinutes: number;
    maxPatients: number | null;
  }> = input.weekly
    .filter(
      (a) =>
        a.facilityId === input.facilityId &&
        a.dayOfWeek === dayOfWeek &&
        (!a.effectiveFrom || a.effectiveFrom <= input.date) &&
        (!a.effectiveTo || a.effectiveTo >= input.date),
    )
    .map((a) => ({
      startsAt: a.startsAt,
      endsAt: a.endsAt,
      slotMinutes: a.slotMinutes,
      maxPatients: a.maxPatients,
    }));

  const todaysExceptions = input.exceptions.filter(
    (e) =>
      (e.facilityId === null || e.facilityId === input.facilityId) &&
      e.startsOn <= input.date &&
      e.endsOn >= input.date,
  );
  for (const exception of todaysExceptions) {
    if (exception.kind === "extra_session" && exception.startsAt && exception.endsAt) {
      sessions.push({
        startsAt: exception.startsAt,
        endsAt: exception.endsAt,
        slotMinutes: sessions[0]?.slotMinutes ?? 15,
        maxPatients: null,
      });
    }
  }
  sessions.sort((a, b) => a.startsAt.localeCompare(b.startsAt));

  const blockers = todaysExceptions.filter((e) => e.kind !== "extra_session");
  return sessions.map((session) => {
    const allSlots = generateSlotStarts(session.startsAt, session.endsAt, session.slotMinutes);
    const blockedSlots = new Set<string>();
    let blockedBy: string | null = null;
    for (const blocker of blockers) {
      if (!blocker.startsAt || !blocker.endsAt) {
        allSlots.forEach((slot) => blockedSlots.add(slot));
        blockedBy = blocker.kind;
      } else {
        for (const slot of allSlots) {
          if (slot >= blocker.startsAt && slot < blocker.endsAt) {
            blockedSlots.add(slot);
            blockedBy = blocker.kind;
          }
        }
      }
    }
    const slots = allSlots.filter((slot) => !blockedSlots.has(slot));
    const rule = input.capacityRule;
    const caps = [slots.length];
    if (session.maxPatients !== null) caps.push(session.maxPatients);
    if (rule?.maxPerSession != null) caps.push(rule.maxPerSession);
    const capacity = Math.min(...caps);
    const booked = input.bookedInWindow(session.startsAt, session.endsAt);
    let remaining = Math.max(0, capacity - booked);
    if (rule?.maxPerDay != null) {
      remaining = Math.min(remaining, Math.max(0, rule.maxPerDay - input.bookedThatDay));
    }
    return {
      date: input.date,
      facilityId: input.facilityId,
      startsAt: session.startsAt,
      endsAt: session.endsAt,
      slotMinutes: session.slotMinutes,
      slots,
      capacity,
      booked,
      capacityRemaining: remaining,
      blockedBy: slots.length === 0 ? blockedBy : null,
    };
  });
}

function basicPatient(patient: PatientRecord): Record<string, unknown> {
  return {
    id: patient.id,
    patientNumber: patient.patientNumber,
    fullName: patient.fullName,
    dateOfBirth: patient.dateOfBirth,
    sex: patient.sex,
    phone: patient.phone,
    email: patient.email,
    addressLine: patient.addressLine,
    city: patient.city,
    emergencyContactName: patient.emergencyContactName,
    emergencyContactPhone: patient.emergencyContactPhone,
    version: patient.version,
    createdAt: patient.createdAt,
    updatedAt: patient.updatedAt,
  };
}

const DOWNLOAD_URL_TTL_SECONDS = 300;

/** Storage keys are internal; never expose them to clients. */
function publicDocument(
  document: import("./store").PatientDocumentRecord,
): Record<string, unknown> {
  const { storageKey, ...rest } = document;
  void storageKey;
  return rest;
}

export class ClinicService {
  constructor(
    private readonly store: ClinicStore,
    private readonly storage: DocumentStorage,
  ) {}

  /** Clinical fields need encounters.read; receptionist/billing and
   *  clinic administrators deliberately do not have it. */
  private canSeeClinical(principal: Principal): boolean {
    return principalHasPermissionInScope(principal, "encounters.read");
  }

  private async requirePatient(
    tx: ClinicStore,
    principal: Principal,
    patientId: string,
  ): Promise<PatientRecord> {
    const patient = await tx.findPatient(principal.organizationId, patientId);
    if (!patient) throw new ClinicError(404, "patient not found");
    return patient;
  }

  private async requirePractitioner(
    tx: ClinicStore,
    principal: Principal,
    practitionerId: string,
  ): Promise<PractitionerRecord> {
    const practitioner = await tx.findPractitioner(principal.organizationId, practitionerId);
    if (!practitioner) throw new ClinicError(404, "practitioner not found");
    return practitioner;
  }

  async registerPatient(
    principal: Principal,
    input: PatientCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const phones = [
        input.phone ?? "",
        ...input.contacts.filter((c) => c.contactType === "phone").map((c) => c.value),
      ].filter(Boolean);
      const candidates = await tx.findDuplicateCandidates(principal.organizationId, {
        fullName: input.fullName,
        dateOfBirth: input.dateOfBirth ?? null,
        phones,
        identifierValues: input.identifiers.map((i) => i.identifierValue),
      });
      if (candidates.length > 0 && !input.confirmDuplicate) {
        const candidateViews = [];
        for (const candidate of candidates) {
          const reasons = duplicateReasons(
            { fullName: input.fullName, dateOfBirth: input.dateOfBirth ?? null, phones },
            candidate,
          );
          if (!reasons.includes("same_phone")) {
            const contacts = await tx.listContacts(principal.organizationId, candidate.id);
            const phoneSet = new Set(phones.map(normalizePhone).filter(Boolean));
            if (contacts.some((c) => phoneSet.has(normalizePhone(c.value)))) {
              reasons.push("same_phone");
            }
          }
          candidateViews.push({
            ...basicPatient(candidate),
            reasons: reasons.length > 0 ? reasons : ["same_identifier"],
          });
        }
        throw new ClinicError(409, "possible duplicate patient", {
          code: "duplicate_patient_warning",
          candidates: candidateViews,
        });
      }
      const value = await tx.allocatePatientNumberValue(principal.organizationId);
      const now = new Date();
      const patient: PatientRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientNumber: formatPatientNumber(value),
        fullName: input.fullName,
        dateOfBirth: input.dateOfBirth ?? null,
        sex: input.sex ?? null,
        bloodGroup: input.bloodGroup ?? null,
        phone: input.phone ?? null,
        email: input.email ?? null,
        addressLine: input.addressLine ?? null,
        city: input.city ?? null,
        emergencyContactName: input.emergencyContactName ?? null,
        emergencyContactPhone: input.emergencyContactPhone ?? null,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      try {
        await tx.createPatient(patient);
        for (const contact of input.contacts) {
          await tx.createContact({
            id: randomUUID(),
            organizationId: principal.organizationId,
            patientId: patient.id,
            contactType: contact.contactType,
            value: contact.value,
            isPrimary: contact.isPrimary,
          });
        }
        for (const identifier of input.identifiers) {
          await tx.createIdentifier({
            id: randomUUID(),
            organizationId: principal.organizationId,
            patientId: patient.id,
            identifierType: identifier.identifierType,
            identifierValue: identifier.identifierValue,
            issuingAuthority: identifier.issuingAuthority ?? null,
          });
        }
      } catch (error) {
        if (error instanceof ClinicStoreConflict) throw new ClinicError(409, error.message);
        throw error;
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.created",
        entityType: "patient",
        entityId: patient.id,
        after: {
          patientNumber: patient.patientNumber,
          duplicateConfirmed: candidates.length > 0,
          facilityId: input.facilityId ?? null,
        },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return basicPatient(patient);
    });
  }

  async searchPatients(
    principal: Principal,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const result = await tx.searchPatients(principal.organizationId, query, page, pageSize);
      return {
        items: result.items.map(basicPatient),
        total: result.total,
        page,
        pageSize,
      };
    });
  }

  async getPatientProfile(
    principal: Principal,
    patientId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const patient = await this.requirePatient(tx, principal, patientId);
      const contacts = await tx.listContacts(principal.organizationId, patientId);
      const identifiers = await tx.listIdentifiers(principal.organizationId, patientId);
      const profile: Record<string, unknown> = {
        ...basicPatient(patient),
        contacts,
        identifiers,
        clinical: null,
      };
      if (this.canSeeClinical(principal)) {
        profile.bloodGroup = patient.bloodGroup;
        profile.clinical = await this.clinicalSummary(tx, principal, patientId);
        await tx.audit({
          organizationId: principal.organizationId,
          actorUserId: principal.userId,
          action: "patient.clinical_profile_read",
          entityType: "patient",
          entityId: patientId,
          ipAddress: meta.ipAddress,
          userAgent: meta.userAgent,
        });
      }
      return profile;
    });
  }

  private async clinicalSummary(
    tx: ClinicStore,
    principal: Principal,
    patientId: string,
  ): Promise<Record<string, unknown>> {
    const [allergies, conditions, medicalHistory] = await Promise.all([
      tx.listAllergies(principal.organizationId, patientId),
      tx.listConditions(principal.organizationId, patientId),
      tx.listMedicalHistory(principal.organizationId, patientId),
    ]);
    return { allergies, conditions, medicalHistory };
  }

  async getClinical(
    principal: Principal,
    patientId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    if (!this.canSeeClinical(principal)) {
      throw new ClinicError(403, "missing permission: encounters.read");
    }
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const patient = await this.requirePatient(tx, principal, patientId);
      const clinical = await this.clinicalSummary(tx, principal, patientId);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.clinical_profile_read",
        entityType: "patient",
        entityId: patientId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { patientId, bloodGroup: patient.bloodGroup, ...clinical };
    });
  }

  async updatePatient(
    principal: Principal,
    patientId: string,
    input: PatientUpdateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const { version, ...patch } = input;
      const updated = await tx.updatePatient(
        principal.organizationId,
        patientId,
        version,
        patch as Partial<PatientRecord>,
      );
      if (!updated) {
        throw new ClinicError(409, "patient was changed by someone else; reload and retry");
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.updated",
        entityType: "patient",
        entityId: patientId,
        after: { fields: Object.keys(patch), version: updated.version },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return basicPatient(updated);
    });
  }

  async addContact(
    principal: Principal,
    patientId: string,
    input: PatientContactInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const contact = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientId,
        contactType: input.contactType,
        value: input.value,
        isPrimary: input.isPrimary,
      };
      await tx.createContact(contact);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.contact_added",
        entityType: "patient",
        entityId: patientId,
        after: { contactType: input.contactType },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return contact;
    });
  }

  async deleteContact(
    principal: Principal,
    patientId: string,
    contactId: string,
    meta: RequestMeta = {},
  ): Promise<{ ok: true }> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const deleted = await tx.deleteContact(principal.organizationId, patientId, contactId);
      if (!deleted) throw new ClinicError(404, "contact not found");
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.contact_removed",
        entityType: "patient",
        entityId: patientId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ok: true as const };
    });
  }

  async addIdentifier(
    principal: Principal,
    patientId: string,
    input: PatientIdentifierInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const identifier = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientId,
        identifierType: input.identifierType,
        identifierValue: input.identifierValue,
        issuingAuthority: input.issuingAuthority ?? null,
      };
      try {
        await tx.createIdentifier(identifier);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) throw new ClinicError(409, error.message);
        throw error;
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.identifier_added",
        entityType: "patient",
        entityId: patientId,
        after: { identifierType: input.identifierType },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return identifier;
    });
  }

  async deleteIdentifier(
    principal: Principal,
    patientId: string,
    identifierId: string,
    meta: RequestMeta = {},
  ): Promise<{ ok: true }> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const deleted = await tx.deleteIdentifier(principal.organizationId, patientId, identifierId);
      if (!deleted) throw new ClinicError(404, "identifier not found");
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.identifier_removed",
        entityType: "patient",
        entityId: patientId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ok: true as const };
    });
  }

  async addAllergy(
    principal: Principal,
    patientId: string,
    input: AllergyInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const allergy = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientId,
        substance: input.substance,
        reaction: input.reaction ?? null,
        severity: input.severity ?? null,
        recordedByUserId: principal.userId,
        createdAt: new Date(),
      };
      await tx.createAllergy(allergy);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.allergy_recorded",
        entityType: "patient",
        entityId: patientId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return allergy;
    });
  }

  async addCondition(
    principal: Principal,
    patientId: string,
    input: ConditionInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const condition = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientId,
        name: input.name,
        code: input.code ?? null,
        status: input.status,
        diagnosedOn: input.diagnosedOn ?? null,
        notes: input.notes ?? null,
        recordedByUserId: principal.userId,
        createdAt: new Date(),
      };
      await tx.createCondition(condition);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.condition_recorded",
        entityType: "patient",
        entityId: patientId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return condition;
    });
  }

  async addMedicalHistory(
    principal: Principal,
    patientId: string,
    input: MedicalHistoryInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const entry = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientId,
        category: input.category,
        title: input.title,
        description: input.description ?? null,
        occurredOn: input.occurredOn ?? null,
        recordedByUserId: principal.userId,
        createdAt: new Date(),
      };
      await tx.createMedicalHistory(entry);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "patient.medical_history_recorded",
        entityType: "patient",
        entityId: patientId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return entry;
    });
  }

  private canUploadDocument(principal: Principal): boolean {
    return (
      principalHasPermissionInScope(principal, "patients.update") ||
      principalHasPermissionInScope(principal, "encounters.create")
    );
  }

  private canDownloadDocument(principal: Principal): boolean {
    return (
      principalHasPermissionInScope(principal, "encounters.read") ||
      principalHasPermissionInScope(principal, "patients.update")
    );
  }

  async uploadDocument(
    principal: Principal,
    patientId: string,
    input: PatientDocumentUploadInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    if (!this.canUploadDocument(principal)) {
      throw new ClinicError(403, "missing permission to upload patient documents");
    }
    if (!/^[A-Za-z0-9+/]+={0,2}$/.test(input.contentBase64.replace(/\s/g, ""))) {
      throw new ClinicError(400, "document content is not valid base64");
    }
    const bytes = Buffer.from(input.contentBase64, "base64");
    if (bytes.length === 0) throw new ClinicError(400, "document content is empty");
    if (bytes.length > MAX_DOCUMENT_BYTES) {
      throw new ClinicError(413, `document exceeds ${MAX_DOCUMENT_BYTES} bytes`);
    }
    if (sniffDocumentMime(bytes) !== input.mimeType) {
      throw new ClinicError(
        400,
        "document content does not match its declared type (PDF, PNG, JPEG, or WebP only)",
      );
    }
    const documentId = randomUUID();
    const extension =
      input.mimeType === "application/pdf"
        ? "pdf"
        : input.mimeType === "image/png"
          ? "png"
          : input.mimeType === "image/webp"
            ? "webp"
            : "jpg";
    const storageKey = `${principal.organizationId}/patients/${patientId}/${documentId}.${extension}`;
    await this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      if (input.facilityId) {
        const facility = await tx.findFacility(principal.organizationId, input.facilityId);
        if (!facility) throw new ClinicError(400, "facility not found");
      }
    });
    try {
      await this.storage.put(storageKey, bytes, input.mimeType);
    } catch (error) {
      if (error instanceof StorageUnavailableError) throw new ClinicError(503, error.message);
      throw error;
    }
    try {
      return await this.store.withTenant(principal.organizationId, async (tx) => {
        await this.requirePatient(tx, principal, patientId);
        if (input.facilityId) {
          const facility = await tx.findFacility(principal.organizationId, input.facilityId);
          if (!facility) throw new ClinicError(400, "facility not found");
        }
        const document = {
          id: documentId,
          organizationId: principal.organizationId,
          facilityId: input.facilityId ?? null,
          patientId,
          documentType: input.documentType,
          title: input.title,
          storageKey,
          mimeType: input.mimeType,
          sizeBytes: bytes.length,
          checksumSha256: createHash("sha256").update(bytes).digest("hex"),
          uploadedByUserId: principal.userId,
          createdAt: new Date(),
        };
        await tx.createDocument(document);
        await tx.audit({
          organizationId: principal.organizationId,
          facilityId: document.facilityId,
          actorUserId: principal.userId,
          action: "patient.document_uploaded",
          entityType: "document",
          entityId: documentId,
          after: { patientId, documentType: input.documentType, sizeBytes: bytes.length },
          ipAddress: meta.ipAddress,
          userAgent: meta.userAgent,
        });
        return publicDocument(document);
      });
    } catch (error) {
      await this.storage.delete(storageKey).catch(() => undefined);
      throw error;
    }
  }

  async listDocuments(
    principal: Principal,
    patientId: string,
  ): Promise<Array<Record<string, unknown>>> {
    if (!this.canDownloadDocument(principal)) {
      throw new ClinicError(403, "missing permission to read patient documents");
    }
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const documents = await tx.listDocuments(principal.organizationId, patientId);
      return documents.map(publicDocument);
    });
  }

  async documentDownloadUrl(
    principal: Principal,
    patientId: string,
    documentId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    if (!this.canDownloadDocument(principal)) {
      throw new ClinicError(403, "missing permission to download patient documents");
    }
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePatient(tx, principal, patientId);
      const document = await tx.findDocument(principal.organizationId, patientId, documentId);
      if (!document) throw new ClinicError(404, "document not found");
      let url: string;
      try {
        url = await this.storage.signedDownloadUrl(document.storageKey, DOWNLOAD_URL_TTL_SECONDS, {
          organizationId: principal.organizationId,
          patientId,
          documentId,
          userId: principal.userId,
        });
      } catch (error) {
        if (error instanceof StorageUnavailableError) throw new ClinicError(503, error.message);
        throw error;
      }
      await tx.recordDocumentAccess({
        organizationId: principal.organizationId,
        documentId,
        userId: principal.userId,
        action: "download_url_issued",
        ipAddress: meta.ipAddress ?? null,
      });
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: document.facilityId,
        actorUserId: principal.userId,
        action: "patient.document_download_url_issued",
        entityType: "document",
        entityId: documentId,
        after: { patientId },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { url, expiresInSeconds: DOWNLOAD_URL_TTL_SECONDS };
    });
  }

  /* ---------------- Practitioners ---------------- */

  async createPractitioner(
    principal: Principal,
    input: PractitionerCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const now = new Date();
      const practitioner: PractitionerRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        userId: input.userId ?? null,
        fullName: input.fullName,
        title: input.title ?? null,
        specialty: input.specialty ?? null,
        registrationNumber: input.registrationNumber ?? null,
        phone: input.phone ?? null,
        email: input.email ?? null,
        consultationFeeMinor: input.consultationFeeMinor ?? null,
        consultationFeeCurrency: input.consultationFeeCurrency ?? null,
        status: "active",
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      try {
        await tx.createPractitioner(practitioner);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) throw new ClinicError(409, error.message);
        throw error;
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.created",
        entityType: "practitioner",
        entityId: practitioner.id,
        after: { specialty: practitioner.specialty },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...practitioner };
    });
  }

  async listPractitioners(
    principal: Principal,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const result = await tx.listPractitioners(principal.organizationId, query, page, pageSize);
      return { items: result.items, total: result.total, page, pageSize };
    });
  }

  async getPractitioner(
    principal: Principal,
    practitionerId: string,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const practitioner = await this.requirePractitioner(tx, principal, practitionerId);
      const [credentials, assignments, availability, exceptions, capacityRules] = await Promise.all(
        [
          tx.listCredentials(principal.organizationId, practitionerId),
          tx.listAssignments(principal.organizationId, practitionerId),
          tx.listAvailability(principal.organizationId, practitionerId),
          tx.listExceptions(principal.organizationId, practitionerId),
          tx.listCapacityRules(principal.organizationId, practitionerId),
        ],
      );
      return { ...practitioner, credentials, assignments, availability, exceptions, capacityRules };
    });
  }

  async updatePractitioner(
    principal: Principal,
    practitionerId: string,
    input: PractitionerUpdateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const { version, ...patch } = input;
      let updated: PractitionerRecord | null;
      try {
        updated = await tx.updatePractitioner(
          principal.organizationId,
          practitionerId,
          version,
          patch as Partial<PractitionerRecord>,
        );
      } catch (error) {
        if (error instanceof ClinicStoreConflict) throw new ClinicError(409, error.message);
        throw error;
      }
      if (!updated) {
        throw new ClinicError(409, "practitioner was changed by someone else; reload and retry");
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.updated",
        entityType: "practitioner",
        entityId: practitionerId,
        after: { fields: Object.keys(patch), version: updated.version },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...updated };
    });
  }

  async addCredential(
    principal: Principal,
    practitionerId: string,
    input: PractitionerCredentialInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const credential = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        practitionerId,
        credentialType: input.credentialType,
        credentialNumber: input.credentialNumber,
        issuingAuthority: input.issuingAuthority ?? null,
        issuedOn: input.issuedOn ?? null,
        expiresOn: input.expiresOn ?? null,
        verified: input.verified,
      };
      try {
        await tx.createCredential(credential);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) throw new ClinicError(409, error.message);
        throw error;
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.credential_added",
        entityType: "practitioner",
        entityId: practitionerId,
        after: { credentialType: input.credentialType, verified: input.verified },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return credential;
    });
  }

  async updateCredential(
    principal: Principal,
    practitionerId: string,
    credentialId: string,
    input: PractitionerCredentialInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      let credential;
      try {
        credential = await tx.updateCredential(
          principal.organizationId,
          practitionerId,
          credentialId,
          {
            credentialType: input.credentialType,
            credentialNumber: input.credentialNumber,
            issuingAuthority: input.issuingAuthority ?? null,
            issuedOn: input.issuedOn ?? null,
            expiresOn: input.expiresOn ?? null,
            verified: input.verified,
          },
        );
      } catch (error) {
        if (error instanceof ClinicStoreConflict) throw new ClinicError(409, error.message);
        throw error;
      }
      if (!credential) throw new ClinicError(404, "credential not found");
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.credential_updated",
        entityType: "practitioner",
        entityId: practitionerId,
        after: { credentialType: input.credentialType, verified: input.verified },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...credential };
    });
  }

  async deleteCredential(
    principal: Principal,
    practitionerId: string,
    credentialId: string,
    meta: RequestMeta = {},
  ): Promise<{ ok: true }> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const deleted = await tx.deleteCredential(
        principal.organizationId,
        practitionerId,
        credentialId,
      );
      if (!deleted) throw new ClinicError(404, "credential not found");
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.credential_removed",
        entityType: "practitioner",
        entityId: practitionerId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ok: true as const };
    });
  }

  private async validateAssignmentTargets(
    tx: ClinicStore,
    principal: Principal,
    facilityId: string,
    departmentId: string | null,
    roomId: string | null,
  ): Promise<void> {
    const facility = await tx.findFacility(principal.organizationId, facilityId);
    if (!facility) throw new ClinicError(400, "facility not found");
    if (
      departmentId &&
      !(await tx.departmentInFacility(principal.organizationId, facilityId, departmentId))
    ) {
      throw new ClinicError(400, "department does not belong to this facility");
    }
    if (
      roomId &&
      !(await tx.roomInFacility(principal.organizationId, facilityId, roomId, departmentId))
    ) {
      throw new ClinicError(400, "room does not belong to this facility/department");
    }
  }

  async addAssignment(
    principal: Principal,
    practitionerId: string,
    input: PractitionerAssignmentInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      await this.validateAssignmentTargets(
        tx,
        principal,
        input.facilityId,
        input.departmentId ?? null,
        input.roomId ?? null,
      );
      const assignment = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        practitionerId,
        facilityId: input.facilityId,
        departmentId: input.departmentId ?? null,
        roomId: input.roomId ?? null,
        isPrimary: input.isPrimary,
      };
      try {
        await tx.createAssignment(assignment);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) throw new ClinicError(409, error.message);
        throw error;
      }
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        actorUserId: principal.userId,
        action: "practitioner.assigned",
        entityType: "practitioner",
        entityId: practitionerId,
        after: { departmentId: assignment.departmentId, roomId: assignment.roomId },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return assignment;
    });
  }

  async updateAssignment(
    principal: Principal,
    practitionerId: string,
    assignmentId: string,
    input: { departmentId?: string | null; roomId?: string | null; isPrimary?: boolean },
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const existing = await tx.findAssignment(
        principal.organizationId,
        practitionerId,
        assignmentId,
      );
      if (!existing) throw new ClinicError(404, "assignment not found");
      const departmentId =
        "departmentId" in input ? (input.departmentId ?? null) : existing.departmentId;
      const roomId = "roomId" in input ? (input.roomId ?? null) : existing.roomId;
      await this.validateAssignmentTargets(
        tx,
        principal,
        existing.facilityId,
        departmentId,
        roomId,
      );
      const updated = await tx.updateAssignment(
        principal.organizationId,
        practitionerId,
        assignmentId,
        input,
      );
      if (!updated) throw new ClinicError(404, "assignment not found");
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: existing.facilityId,
        actorUserId: principal.userId,
        action: "practitioner.assignment_updated",
        entityType: "practitioner",
        entityId: practitionerId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...updated };
    });
  }

  async deleteAssignment(
    principal: Principal,
    practitionerId: string,
    assignmentId: string,
    meta: RequestMeta = {},
  ): Promise<{ ok: true }> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const deleted = await tx.deleteAssignment(
        principal.organizationId,
        practitionerId,
        assignmentId,
      );
      if (!deleted) throw new ClinicError(404, "assignment not found");
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.unassigned",
        entityType: "practitioner",
        entityId: practitionerId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ok: true as const };
    });
  }

  async addAvailability(
    principal: Principal,
    practitionerId: string,
    input: AvailabilityInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const facility = await tx.findFacility(principal.organizationId, input.facilityId);
      if (!facility) throw new ClinicError(400, "facility not found");
      const availability: AvailabilityRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        practitionerId,
        facilityId: input.facilityId,
        dayOfWeek: input.dayOfWeek,
        startsAt: input.startsAt.slice(0, 5),
        endsAt: input.endsAt.slice(0, 5),
        slotMinutes: input.slotMinutes,
        maxPatients: input.maxPatients ?? null,
        effectiveFrom: input.effectiveFrom ?? null,
        effectiveTo: input.effectiveTo ?? null,
      };
      await tx.createAvailability(availability);
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        actorUserId: principal.userId,
        action: "practitioner.availability_added",
        entityType: "practitioner",
        entityId: practitionerId,
        after: { dayOfWeek: input.dayOfWeek, startsAt: availability.startsAt },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...availability };
    });
  }

  async updateAvailability(
    principal: Principal,
    practitionerId: string,
    availabilityId: string,
    input: Partial<AvailabilityRecord>,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const patch = { ...input };
      if (patch.startsAt) patch.startsAt = patch.startsAt.slice(0, 5);
      if (patch.endsAt) patch.endsAt = patch.endsAt.slice(0, 5);
      const existing = (await tx.listAvailability(principal.organizationId, practitionerId)).find(
        (row) => row.id === availabilityId,
      );
      if (!existing) throw new ClinicError(404, "availability not found");
      const merged = { ...existing, ...patch };
      if (merged.endsAt <= merged.startsAt) {
        throw new ClinicError(400, "endsAt must be after startsAt");
      }
      const updated = await tx.updateAvailability(
        principal.organizationId,
        practitionerId,
        availabilityId,
        patch,
      );
      if (!updated) throw new ClinicError(404, "availability not found");
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: updated.facilityId,
        actorUserId: principal.userId,
        action: "practitioner.availability_updated",
        entityType: "practitioner",
        entityId: practitionerId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...updated };
    });
  }

  async deleteAvailability(
    principal: Principal,
    practitionerId: string,
    availabilityId: string,
    meta: RequestMeta = {},
  ): Promise<{ ok: true }> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const deleted = await tx.deleteAvailability(
        principal.organizationId,
        practitionerId,
        availabilityId,
      );
      if (!deleted) throw new ClinicError(404, "availability not found");
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.availability_removed",
        entityType: "practitioner",
        entityId: practitionerId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ok: true as const };
    });
  }

  async addException(
    principal: Principal,
    practitionerId: string,
    input: PractitionerExceptionInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      if (input.facilityId) {
        const facility = await tx.findFacility(principal.organizationId, input.facilityId);
        if (!facility) throw new ClinicError(400, "facility not found");
      }
      const exception: ExceptionRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        practitionerId,
        facilityId: input.facilityId ?? null,
        kind: input.kind,
        startsOn: input.startsOn,
        endsOn: input.endsOn,
        startsAt: input.startsAt ? input.startsAt.slice(0, 5) : null,
        endsAt: input.endsAt ? input.endsAt.slice(0, 5) : null,
        reason: input.reason ?? null,
      };
      await tx.createException(exception);
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: exception.facilityId,
        actorUserId: principal.userId,
        action: "practitioner.exception_added",
        entityType: "practitioner",
        entityId: practitionerId,
        after: { kind: input.kind, startsOn: input.startsOn, endsOn: input.endsOn },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...exception };
    });
  }

  async deleteException(
    principal: Principal,
    practitionerId: string,
    exceptionId: string,
    meta: RequestMeta = {},
  ): Promise<{ ok: true }> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const deleted = await tx.deleteException(
        principal.organizationId,
        practitionerId,
        exceptionId,
      );
      if (!deleted) throw new ClinicError(404, "exception not found");
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "practitioner.exception_removed",
        entityType: "practitioner",
        entityId: practitionerId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ok: true as const };
    });
  }

  async setCapacityRule(
    principal: Principal,
    practitionerId: string,
    input: CapacityRuleInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      if (input.facilityId) {
        const facility = await tx.findFacility(principal.organizationId, input.facilityId);
        if (!facility) throw new ClinicError(400, "facility not found");
      }
      const rule = await tx.upsertCapacityRule({
        id: randomUUID(),
        organizationId: principal.organizationId,
        practitionerId,
        facilityId: input.facilityId ?? null,
        maxPerSession: input.maxPerSession ?? null,
        maxPerDay: input.maxPerDay ?? null,
        effectiveFrom: input.effectiveFrom ?? null,
        effectiveTo: input.effectiveTo ?? null,
      });
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: rule.facilityId,
        actorUserId: principal.userId,
        action: "practitioner.capacity_rule_set",
        entityType: "practitioner",
        entityId: practitionerId,
        after: { maxPerSession: rule.maxPerSession, maxPerDay: rule.maxPerDay },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...rule };
    });
  }

  /**
   * Availability for a date range, consumed by Phase 5 appointments:
   * weekly sessions minus leave/holiday/exceptions, slot starts in
   * facility-local wall time, capacity remaining after booked
   * appointments and capacity rules.
   */
  async availabilitySlots(
    principal: Principal,
    practitionerId: string,
    query: AvailabilitySlotsQuery,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.requirePractitioner(tx, principal, practitionerId);
      const facility = await tx.findFacility(principal.organizationId, query.facilityId);
      if (!facility) throw new ClinicError(404, "facility not found");
      const [weekly, exceptions, rules] = await Promise.all([
        tx.listAvailability(principal.organizationId, practitionerId, query.facilityId),
        tx.listExceptions(principal.organizationId, practitionerId),
        tx.listCapacityRules(principal.organizationId, practitionerId),
      ]);
      const days: Array<{ date: string; sessions: DaySession[] }> = [];
      const start = Date.parse(`${query.from}T00:00:00Z`);
      const end = Date.parse(`${query.to}T00:00:00Z`);
      for (let cursor = start; cursor <= end; cursor += 86_400_000) {
        const date = new Date(cursor).toISOString().slice(0, 10);
        const rule =
          rules.find(
            (r) =>
              r.facilityId === query.facilityId &&
              (!r.effectiveFrom || r.effectiveFrom <= date) &&
              (!r.effectiveTo || r.effectiveTo >= date),
          ) ??
          rules.find(
            (r) =>
              r.facilityId === null &&
              (!r.effectiveFrom || r.effectiveFrom <= date) &&
              (!r.effectiveTo || r.effectiveTo >= date),
          ) ??
          null;
        const bookedThatDay = await tx.countBookedAppointments({
          organizationId: principal.organizationId,
          practitionerId,
          facilityId: query.facilityId,
          serviceDate: date,
          timezone: facility.timezone,
        });
        // Pre-count each distinct session window for the pure helper.
        const windowCounts = new Map<string, number>();
        const dayOfWeek = new Date(`${date}T00:00:00Z`).getUTCDay();
        for (const session of weekly.filter((a) => a.dayOfWeek === dayOfWeek)) {
          const key = `${session.startsAt}-${session.endsAt}`;
          if (!windowCounts.has(key)) {
            windowCounts.set(
              key,
              await tx.countBookedAppointments({
                organizationId: principal.organizationId,
                practitionerId,
                facilityId: query.facilityId,
                serviceDate: date,
                timezone: facility.timezone,
                startsAt: session.startsAt,
                endsAt: session.endsAt,
              }),
            );
          }
        }
        const sessions = computeDaySessions({
          date,
          facilityId: query.facilityId,
          weekly,
          exceptions,
          capacityRule: rule,
          bookedThatDay,
          bookedInWindow: (startsAt, endsAt) => windowCounts.get(`${startsAt}-${endsAt}`) ?? 0,
        });
        days.push({ date, sessions });
      }
      return {
        practitionerId,
        facilityId: query.facilityId,
        timezone: facility.timezone,
        from: query.from,
        to: query.to,
        days,
      };
    });
  }
}
