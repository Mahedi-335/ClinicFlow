import { randomUUID } from "node:crypto";
import type {
  ClinicalNoteAmendInput,
  ClinicalNoteContent,
  ClinicalNoteDraftInput,
  EncounterCancelInput,
  EncounterListQuery,
  EncounterStartInput,
  Permission,
  PrescriptionAmendInput,
  PrescriptionCreateInput,
  PrescriptionItemInput,
  PrescriptionListQuery,
  PrescriptionUpdateInput,
  VitalsCreateInput,
} from "@clinicflow/shared";
import {
  principalHasPermission,
  principalHasPermissionInScope,
  type Principal,
  type RequestMeta,
} from "../auth/auth.service";
import { ClinicError } from "./clinic.service";
import type { QueueEvent, QueueEvents } from "./queue-events";
import {
  ClinicStoreConflict,
  type AllergyRecord,
  type ClinicalNoteRecord,
  type ClinicStore,
  type EncounterRecord,
  type ObservationRecord,
  type PatientRecord,
  type PractitionerRecord,
  type PrescriptionItemRecord,
  type PrescriptionRecord,
  type QueueEntryRecord,
} from "./store";

/**
 * Phase 6: consultation + prescription.
 *
 * Clinical-safety rules locked here (PRD):
 * - The system only records what authorized humans enter. There is
 *   no autonomous diagnosis, treatment recommendation, prescription
 *   approval, or medication change anywhere in this service.
 * - Signed notes and prescriptions are never overwritten. An
 *   amendment inserts a new signed version that supersedes the
 *   original; every version stays retrievable.
 * - Allergy matching only warns. A prescriber must explicitly
 *   confirm the warning to proceed; nothing is auto-blocked or
 *   auto-prescribed.
 * - Who can do what (shared role map, not widened here):
 *   encounters.read   doctor, nurse, medical director, owner
 *   encounters.create doctor, nurse, medical director, owner
 *                     (start encounter, record vitals, draft note)
 *   encounters.finalize doctor, medical director, owner
 *                     (sign note, complete/cancel encounter)
 *   prescriptions.create / prescriptions.sign
 *                     doctor, medical director, owner
 *   Receptionist and billing have none of these: 403 on every
 *   clinical endpoint in this service.
 */

export function requireClinicalPermission(
  principal: Principal,
  permission: Permission,
  facilityId?: string | null,
): void {
  if (!principalHasPermission(principal, permission, facilityId)) {
    throw new ClinicError(403, `missing permission: ${permission}`);
  }
}

export function requireAnyClinicalPermission(
  principal: Principal,
  permissions: Permission[],
  facilityId?: string | null,
  options?: { impliedFacilityScope?: boolean },
): void {
  // impliedFacilityScope is only for org-level records (diagnostic
  // catalog): a single-facility scoped grant then applies without an
  // explicit facilityId. Facility-partitioned callers must pass the
  // entity/query facilityId and leave this off.
  const ok = permissions.some((p) =>
    options?.impliedFacilityScope && facilityId == null
      ? principalHasPermissionInScope(principal, p)
      : principalHasPermission(principal, p, facilityId),
  );
  if (!ok) {
    throw new ClinicError(403, `missing permission: one of ${permissions.join(", ")}`);
  }
}

export async function auditClinical(
  tx: ClinicStore,
  principal: Principal,
  input: {
    facilityId?: string | null;
    action: string;
    entityType: string;
    entityId: string;
    after?: Record<string, unknown>;
  },
  meta: RequestMeta,
): Promise<void> {
  await tx.audit({
    organizationId: principal.organizationId,
    facilityId: input.facilityId ?? null,
    actorUserId: principal.userId,
    action: input.action,
    entityType: input.entityType,
    entityId: input.entityId,
    after: input.after,
    ipAddress: meta.ipAddress,
    userAgent: meta.userAgent,
  });
}

export function isMedicalLeadership(principal: Principal): boolean {
  return principal.roles.some(
    (assignment) =>
      assignment.role === "medical_director" || assignment.role === "organization_owner",
  );
}

export function formatPrescriptionNumber(value: number): string {
  return `RX-${String(value).padStart(6, "0")}`;
}

/** Quantity from a numeric frequency code (1+0+1) or a known code
 *  (OD/BD/TDS/QID/HS) times duration. SOS/PRN stays unknown. */
export function computeQuantity(
  frequencyCode: string,
  durationDays: number | null | undefined,
): number | null {
  if (!durationDays) return null;
  const code = frequencyCode.trim().toUpperCase();
  const known: Record<string, number> = { OD: 1, HS: 1, BD: 2, TDS: 3, QID: 4 };
  const perDay: number | null = /^\d+(\.\d+)?(\+\d+(\.\d+)?)+$/.test(code)
    ? code.split("+").reduce((sum, part) => sum + Number(part), 0)
    : (known[code] ?? null);
  if (perDay === null || perDay <= 0) return null;
  return Math.ceil(perDay * durationDays);
}

function normalizeMedicine(value: string): string {
  return value.toLowerCase().replace(/[^a-z0-9]/g, "");
}

export interface AllergyWarning {
  medicineName: string;
  substance: string;
  reaction: string | null;
  severity: string | null;
}

/** Simple normalized-name match against recorded allergies.
 *  A warning aid for the prescriber, never a clinical decision. */
export function findAllergyWarnings(
  items: Array<{ medicineName: string; genericName?: string | null }>,
  allergies: AllergyRecord[],
): AllergyWarning[] {
  const warnings: AllergyWarning[] = [];
  for (const item of items) {
    const names = [item.medicineName, item.genericName ?? ""]
      .map(normalizeMedicine)
      .filter((name) => name.length >= 3);
    for (const allergy of allergies) {
      const substance = normalizeMedicine(allergy.substance);
      if (substance.length < 3) continue;
      const matched = names.some((name) => name.includes(substance) || substance.includes(name));
      if (matched) {
        warnings.push({
          medicineName: item.medicineName,
          substance: allergy.substance,
          reaction: allergy.reaction,
          severity: allergy.severity,
        });
      }
    }
  }
  return warnings;
}

export function computeBmi(weightKg: number, heightCm: number): number {
  const heightM = heightCm / 100;
  return Math.round((weightKg / (heightM * heightM)) * 10) / 10;
}

const VITAL_DEFINITIONS: Array<{
  field: keyof VitalsCreateInput;
  code: string;
  display: string;
  unit: string | null;
}> = [
  { field: "systolicBp", code: "systolic_bp", display: "Systolic BP", unit: "mmHg" },
  { field: "diastolicBp", code: "diastolic_bp", display: "Diastolic BP", unit: "mmHg" },
  { field: "pulseBpm", code: "pulse", display: "Pulse", unit: "bpm" },
  { field: "respiratoryRate", code: "respiratory_rate", display: "Respiratory rate", unit: "/min" },
  { field: "spo2Percent", code: "spo2", display: "SpO2", unit: "%" },
  { field: "weightKg", code: "weight", display: "Weight", unit: "kg" },
  { field: "heightCm", code: "height", display: "Height", unit: "cm" },
  { field: "bloodGlucoseMgDl", code: "blood_glucose", display: "Blood glucose", unit: "mg/dL" },
];

export class ConsultationService {
  constructor(
    private readonly store: ClinicStore,
    private readonly events: QueueEvents,
  ) {}

  private async run<T>(
    principal: Principal,
    work: (tx: ClinicStore, publish: (event: QueueEvent) => void) => Promise<T>,
  ): Promise<T> {
    const pending: QueueEvent[] = [];
    const result = await this.store.withTenant(principal.organizationId, (tx) =>
      work(tx, (event) => pending.push(event)),
    );
    for (const event of pending) this.events.publish(event);
    return result;
  }

  private publicEncounter(
    encounter: EncounterRecord,
    patient?: PatientRecord | null,
    practitioner?: PractitionerRecord | null,
  ): Record<string, unknown> {
    return {
      id: encounter.id,
      organizationId: encounter.organizationId,
      facilityId: encounter.facilityId,
      patientId: encounter.patientId,
      patientName: patient?.fullName ?? null,
      patientNumber: patient?.patientNumber ?? null,
      practitionerId: encounter.practitionerId,
      practitionerName: practitioner?.fullName ?? null,
      appointmentId: encounter.appointmentId,
      queueEntryId: encounter.queueEntryId,
      status: encounter.status,
      chiefComplaint: encounter.chiefComplaint,
      startedAt: encounter.startedAt,
      completedAt: encounter.completedAt,
      cancelledAt: encounter.cancelledAt,
      cancelReason: encounter.cancelReason,
      version: encounter.version,
      createdAt: encounter.createdAt,
      updatedAt: encounter.updatedAt,
    };
  }

  private publicNote(note: ClinicalNoteRecord): Record<string, unknown> {
    return {
      id: note.id,
      encounterId: note.encounterId,
      patientId: note.patientId,
      authorUserId: note.authorUserId,
      status: note.status,
      content: note.content,
      noteVersion: note.noteVersion,
      supersedesId: note.supersedesId,
      amendmentReason: note.amendmentReason,
      signedAt: note.signedAt,
      signedByUserId: note.signedByUserId,
      version: note.version,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
    };
  }

  private publicPrescription(
    prescription: PrescriptionRecord,
    items: PrescriptionItemRecord[],
  ): Record<string, unknown> {
    return {
      id: prescription.id,
      facilityId: prescription.facilityId,
      encounterId: prescription.encounterId,
      patientId: prescription.patientId,
      practitionerId: prescription.practitionerId,
      status: prescription.status,
      prescriptionNumber: prescription.prescriptionNumber,
      prescriptionVersion: prescription.prescriptionVersion,
      supersedesId: prescription.supersedesId,
      amendmentReason: prescription.amendmentReason,
      advice: prescription.advice,
      followUpDate: prescription.followUpDate,
      allergyWarningConfirmed: prescription.allergyWarningConfirmed,
      signedAt: prescription.signedAt,
      signedByUserId: prescription.signedByUserId,
      version: prescription.version,
      items: items.map((item) => ({
        id: item.id,
        medicineName: item.medicineName,
        genericName: item.genericName,
        strength: item.strength,
        dosageForm: item.dosageForm,
        dose: item.dose,
        route: item.route,
        frequencyCode: item.frequencyCode,
        frequencyText: item.frequencyText,
        durationDays: item.durationDays,
        quantity: item.quantity,
        foodTiming: item.foodTiming,
        instructions: item.instructions,
        sortOrder: item.sortOrder,
      })),
      createdAt: prescription.createdAt,
      updatedAt: prescription.updatedAt,
    };
  }

  private async loadEncounter(
    tx: ClinicStore,
    principal: Principal,
    encounterId: string,
    permission: Permission,
  ): Promise<EncounterRecord> {
    const encounter = await tx.findEncounter(principal.organizationId, encounterId);
    if (!encounter) throw new ClinicError(404, "encounter not found");
    requireClinicalPermission(principal, permission, encounter.facilityId);
    return encounter;
  }

  private async queueEvent(
    tx: ClinicStore,
    principal: Principal,
    action: QueueEvent["action"],
    entry: QueueEntryRecord,
  ): Promise<QueueEvent | null> {
    const queue = await tx.findQueueById(principal.organizationId, entry.queueId);
    if (!queue) return null;
    const [patient, practitioner, room] = await Promise.all([
      tx.findPatient(principal.organizationId, entry.patientId),
      queue.practitionerId
        ? tx.findPractitioner(principal.organizationId, queue.practitionerId)
        : Promise.resolve(null),
      queue.roomId ? tx.findRoom(principal.organizationId, queue.roomId) : Promise.resolve(null),
    ]);
    const practitionerName = practitioner
      ? `${practitioner.title ? `${practitioner.title} ` : ""}${practitioner.fullName}`
      : null;
    return {
      type: "queue.updated",
      action,
      organizationId: principal.organizationId,
      facilityId: queue.facilityId,
      queueId: queue.id,
      at: new Date().toISOString(),
      staff: {
        entry: {
          id: entry.id,
          queueId: entry.queueId,
          facilityId: entry.facilityId,
          appointmentId: entry.appointmentId,
          patientId: entry.patientId,
          patientName: patient?.fullName ?? null,
          patientNumber: patient?.patientNumber ?? null,
          tokenNumber: entry.tokenNumber,
          serviceDate: entry.serviceDate,
          status: entry.status,
          priority: entry.priority,
        },
        practitionerName,
        roomName: room?.name ?? null,
        serviceDate: queue.serviceDate,
      },
      display: {
        tokenNumber: entry.tokenNumber,
        status: entry.status,
        practitionerName,
        roomName: room?.name ?? null,
        serviceDate: queue.serviceDate,
      },
    };
  }

  /* Encounters ----------------------------------------------------- */

  async startEncounter(
    principal: Principal,
    input: EncounterStartInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.run(principal, async (tx, publish) => {
      let appointmentId: string | null;
      let queueEntry: QueueEntryRecord | null = null;
      if (input.queueEntryId) {
        queueEntry = await tx.findQueueEntry(principal.organizationId, input.queueEntryId);
        if (!queueEntry) throw new ClinicError(404, "queue entry not found");
        requireClinicalPermission(principal, "encounters.create", queueEntry.facilityId);
        if (queueEntry.status !== "serving") {
          throw new ClinicError(
            409,
            `queue entry must be serving to start a consultation (now ${queueEntry.status})`,
            { code: "queue_entry_not_serving", from: queueEntry.status },
          );
        }
        appointmentId = queueEntry.appointmentId;
      } else {
        appointmentId = input.appointmentId ?? null;
      }
      if (!appointmentId) {
        throw new ClinicError(400, "queue entry has no appointment to consult from");
      }
      const appointment = await tx.findAppointment(principal.organizationId, appointmentId);
      if (!appointment) throw new ClinicError(404, "appointment not found");
      requireClinicalPermission(principal, "encounters.create", appointment.facilityId);
      if (!["checked_in", "in_progress"].includes(appointment.status)) {
        throw new ClinicError(
          409,
          `appointment must be checked in to start a consultation (now ${appointment.status})`,
          { code: "appointment_not_checked_in", from: appointment.status },
        );
      }
      const active = await tx.findActiveEncounterForAppointment(
        principal.organizationId,
        appointment.id,
      );
      if (active) {
        throw new ClinicError(409, "appointment already has an active encounter", {
          code: "encounter_already_active",
          encounterId: active.id,
        });
      }
      if (!queueEntry) {
        queueEntry = await tx.findActiveEntryForAppointment(
          principal.organizationId,
          appointment.id,
        );
      }
      // Move the queue entry to serving when consultation starts.
      if (queueEntry && queueEntry.status !== "serving") {
        const siblings = await tx.listQueueEntries(principal.organizationId, queueEntry.queueId);
        if (siblings.some((e) => e.id !== queueEntry!.id && e.status === "serving")) {
          throw new ClinicError(409, "another patient is already being served in this queue", {
            code: "already_serving",
          });
        }
        queueEntry =
          (await tx.updateQueueEntry(principal.organizationId, queueEntry.id, {
            status: "serving",
            servingAt: new Date(),
          })) ?? queueEntry;
        const event = await this.queueEvent(tx, principal, "serving", queueEntry);
        if (event) publish(event);
      }
      if (appointment.status === "checked_in") {
        await tx.updateAppointment(principal.organizationId, appointment.id, {
          status: "in_progress",
        });
        await tx.createAppointmentHistory({
          id: randomUUID(),
          organizationId: principal.organizationId,
          appointmentId: appointment.id,
          fromStatus: "checked_in",
          toStatus: "in_progress",
          changedByUserId: principal.userId,
          note: "consultation started",
          metadata: null,
          createdAt: new Date(),
        });
      }
      const now = new Date();
      const encounter: EncounterRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: appointment.facilityId,
        patientId: appointment.patientId,
        practitionerId: appointment.practitionerId,
        appointmentId: appointment.id,
        queueEntryId: queueEntry?.id ?? null,
        status: "in_progress",
        chiefComplaint: input.chiefComplaint ?? null,
        startedAt: now,
        completedAt: null,
        cancelledAt: null,
        cancelReason: null,
        createdByUserId: principal.userId,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      try {
        await tx.createEncounter(encounter);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) {
          throw new ClinicError(409, error.message, { code: "encounter_already_active" });
        }
        throw error;
      }
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "encounter.started",
          entityType: "encounter",
          entityId: encounter.id,
          after: { appointmentId: appointment.id, patientId: encounter.patientId },
        },
        meta,
      );
      const [patient, practitioner] = await Promise.all([
        tx.findPatient(principal.organizationId, encounter.patientId),
        tx.findPractitioner(principal.organizationId, encounter.practitionerId),
      ]);
      return { encounter: this.publicEncounter(encounter, patient, practitioner) };
    });
  }

  async listEncounters(
    principal: Principal,
    query: EncounterListQuery,
  ): Promise<Record<string, unknown>> {
    requireClinicalPermission(principal, "encounters.read", query.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounters = await tx.listEncounters({
        organizationId: principal.organizationId,
        patientId: query.patientId,
        practitionerId: query.practitionerId,
        facilityId: query.facilityId,
        status: query.status,
      });
      const items = [];
      for (const encounter of encounters) {
        const [patient, practitioner] = await Promise.all([
          tx.findPatient(principal.organizationId, encounter.patientId),
          tx.findPractitioner(principal.organizationId, encounter.practitionerId),
        ]);
        items.push(this.publicEncounter(encounter, patient, practitioner));
      }
      return { items };
    });
  }

  /** Doctor workspace: everything for the consultation in one read. */
  async getWorkspace(
    principal: Principal,
    encounterId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.read");
      const [patient, practitioner, allergies, conditions, history, previous, note, vitals] =
        await Promise.all([
          tx.findPatient(principal.organizationId, encounter.patientId),
          tx.findPractitioner(principal.organizationId, encounter.practitionerId),
          tx.listAllergies(principal.organizationId, encounter.patientId),
          tx.listConditions(principal.organizationId, encounter.patientId),
          tx.listMedicalHistory(principal.organizationId, encounter.patientId),
          tx.listEncounters({
            organizationId: principal.organizationId,
            patientId: encounter.patientId,
            status: "completed",
            limit: 10,
          }),
          tx.findCurrentNote(principal.organizationId, encounter.id),
          tx.listObservations(principal.organizationId, encounter.id),
        ]);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "encounter.read",
          entityType: "encounter",
          entityId: encounter.id,
          after: { patientId: encounter.patientId, workspace: true },
        },
        meta,
      );
      return {
        encounter: this.publicEncounter(encounter, patient, practitioner),
        patient: patient
          ? {
              id: patient.id,
              patientNumber: patient.patientNumber,
              fullName: patient.fullName,
              dateOfBirth: patient.dateOfBirth,
              sex: patient.sex,
              bloodGroup: patient.bloodGroup,
              phone: patient.phone,
              emergencyContactName: patient.emergencyContactName,
              emergencyContactPhone: patient.emergencyContactPhone,
            }
          : null,
        allergies: allergies.map((a) => ({
          id: a.id,
          substance: a.substance,
          reaction: a.reaction,
          severity: a.severity,
          createdAt: a.createdAt,
        })),
        conditions: conditions.map((c) => ({
          id: c.id,
          name: c.name,
          code: c.code,
          status: c.status,
          diagnosedOn: c.diagnosedOn,
          notes: c.notes,
        })),
        medicalHistory: history.map((h) => ({
          id: h.id,
          category: h.category,
          title: h.title,
          description: h.description,
          occurredOn: h.occurredOn,
        })),
        previousEncounters: previous
          .filter((e) => e.id !== encounter.id)
          .map((e) => ({
            id: e.id,
            practitionerId: e.practitionerId,
            chiefComplaint: e.chiefComplaint,
            startedAt: e.startedAt,
            completedAt: e.completedAt,
          })),
        note: note ? this.publicNote(note) : null,
        vitals: this.groupVitals(vitals),
      };
    });
  }

  async completeEncounter(
    principal: Principal,
    encounterId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.run(principal, async (tx, publish) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.finalize");
      if (encounter.status !== "in_progress") {
        throw new ClinicError(409, `encounter is already ${encounter.status}`, {
          code: "invalid_encounter_transition",
          from: encounter.status,
        });
      }
      const now = new Date();
      const updated =
        (await tx.updateEncounter(principal.organizationId, encounter.id, {
          status: "completed",
          completedAt: now,
        })) ?? encounter;
      if (encounter.appointmentId) {
        const appointment = await tx.findAppointment(
          principal.organizationId,
          encounter.appointmentId,
        );
        if (appointment && appointment.status === "in_progress") {
          await tx.updateAppointment(principal.organizationId, appointment.id, {
            status: "completed",
          });
          await tx.createAppointmentHistory({
            id: randomUUID(),
            organizationId: principal.organizationId,
            appointmentId: appointment.id,
            fromStatus: "in_progress",
            toStatus: "completed",
            changedByUserId: principal.userId,
            note: "consultation completed",
            metadata: null,
            createdAt: now,
          });
          await tx.cancelScheduledReminders(principal.organizationId, appointment.id);
        }
      }
      if (encounter.queueEntryId) {
        const entry = await tx.findQueueEntry(principal.organizationId, encounter.queueEntryId);
        if (entry && entry.status === "serving") {
          const completed =
            (await tx.updateQueueEntry(principal.organizationId, entry.id, {
              status: "completed",
              completedAt: now,
            })) ?? entry;
          const event = await this.queueEvent(tx, principal, "completed", completed);
          if (event) publish(event);
        }
      }
      const note = await tx.findCurrentNote(principal.organizationId, encounter.id);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "encounter.completed",
          entityType: "encounter",
          entityId: encounter.id,
          after: { noteStatus: note?.status ?? null },
        },
        meta,
      );
      const [patient, practitioner] = await Promise.all([
        tx.findPatient(principal.organizationId, encounter.patientId),
        tx.findPractitioner(principal.organizationId, encounter.practitionerId),
      ]);
      return {
        encounter: this.publicEncounter(updated, patient, practitioner),
        noteStatus: note?.status ?? null,
      };
    });
  }

  async cancelEncounter(
    principal: Principal,
    encounterId: string,
    input: EncounterCancelInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.run(principal, async (tx, publish) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.finalize");
      if (encounter.status !== "in_progress") {
        throw new ClinicError(409, `encounter is already ${encounter.status}`, {
          code: "invalid_encounter_transition",
          from: encounter.status,
        });
      }
      const now = new Date();
      const updated =
        (await tx.updateEncounter(principal.organizationId, encounter.id, {
          status: "cancelled",
          cancelledAt: now,
          cancelReason: input.reason,
        })) ?? encounter;
      // Patient goes back to called; the appointment stays in
      // progress so a new encounter can start for the same visit.
      if (encounter.queueEntryId) {
        const entry = await tx.findQueueEntry(principal.organizationId, encounter.queueEntryId);
        if (entry && entry.status === "serving") {
          const called =
            (await tx.updateQueueEntry(principal.organizationId, entry.id, {
              status: "called",
              calledAt: now,
              servingAt: null,
            })) ?? entry;
          const event = await this.queueEvent(tx, principal, "called", called);
          if (event) publish(event);
        }
      }
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "encounter.cancelled",
          entityType: "encounter",
          entityId: encounter.id,
          after: { reason: input.reason },
        },
        meta,
      );
      return { encounter: this.publicEncounter(updated) };
    });
  }

  /* Vitals --------------------------------------------------------- */

  private groupVitals(observations: ObservationRecord[]): Array<Record<string, unknown>> {
    const sets = new Map<string, ObservationRecord[]>();
    for (const observation of observations) {
      const list = sets.get(observation.setId) ?? [];
      list.push(observation);
      sets.set(observation.setId, list);
    }
    return [...sets.entries()].map(([setId, rows]) => ({
      setId,
      recordedAt: rows[0]?.recordedAt ?? null,
      recordedByUserId: rows[0]?.recordedByUserId ?? null,
      values: Object.fromEntries(
        rows.map((row) => [
          row.code,
          { display: row.display, value: row.valueNumber, unit: row.unit },
        ]),
      ),
    }));
  }

  async recordVitals(
    principal: Principal,
    encounterId: string,
    input: VitalsCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.create");
      if (encounter.status === "cancelled") {
        throw new ClinicError(409, "cannot record vitals on a cancelled encounter");
      }
      const setId = randomUUID();
      const now = new Date();
      const observations: ObservationRecord[] = [];
      for (const definition of VITAL_DEFINITIONS) {
        const value = input[definition.field];
        if (typeof value !== "number") continue;
        observations.push({
          id: randomUUID(),
          organizationId: principal.organizationId,
          encounterId: encounter.id,
          patientId: encounter.patientId,
          setId,
          code: definition.code,
          display: definition.display,
          valueNumber: value,
          valueText: null,
          unit: definition.unit,
          recordedByUserId: principal.userId,
          recordedAt: now,
        });
      }
      if (input.temperatureValue !== undefined) {
        observations.push({
          id: randomUUID(),
          organizationId: principal.organizationId,
          encounterId: encounter.id,
          patientId: encounter.patientId,
          setId,
          code: "temperature",
          display: "Temperature",
          valueNumber: input.temperatureValue,
          valueText: null,
          unit: input.temperatureUnit === "F" ? "°F" : "°C",
          recordedByUserId: principal.userId,
          recordedAt: now,
        });
      }
      let bmi: number | null = null;
      if (input.weightKg !== undefined && input.heightCm !== undefined) {
        bmi = computeBmi(input.weightKg, input.heightCm);
        observations.push({
          id: randomUUID(),
          organizationId: principal.organizationId,
          encounterId: encounter.id,
          patientId: encounter.patientId,
          setId,
          code: "bmi",
          display: "BMI",
          valueNumber: bmi,
          valueText: null,
          unit: "kg/m²",
          recordedByUserId: principal.userId,
          recordedAt: now,
        });
      }
      await tx.createObservations(observations);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "encounter.vitals_recorded",
          entityType: "encounter",
          entityId: encounter.id,
          after: { setId, codes: observations.map((o) => o.code) },
        },
        meta,
      );
      return { vitals: this.groupVitals(observations)[0], bmi };
    });
  }

  async listVitals(principal: Principal, encounterId: string): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.read");
      const observations = await tx.listObservations(principal.organizationId, encounter.id);
      return { items: this.groupVitals(observations) };
    });
  }

  /* Clinical notes ------------------------------------------------- */

  async getNote(
    principal: Principal,
    encounterId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.read");
      const note = await tx.findCurrentNote(principal.organizationId, encounter.id);
      if (note) {
        await auditClinical(
          tx,
          principal,
          {
            facilityId: encounter.facilityId,
            action: "clinical_note.read",
            entityType: "clinical_note",
            entityId: note.id,
            after: { encounterId: encounter.id, noteVersion: note.noteVersion },
          },
          meta,
        );
      }
      return { note: note ? this.publicNote(note) : null };
    });
  }

  async listNoteVersions(
    principal: Principal,
    encounterId: string,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.read");
      const notes = await tx.listClinicalNotes(principal.organizationId, encounter.id);
      return { items: notes.map((note) => this.publicNote(note)) };
    });
  }

  /** Create or autosave the draft note. First save creates the
   *  draft (version 1); later saves must send the current version. */
  async saveNoteDraft(
    principal: Principal,
    encounterId: string,
    input: ClinicalNoteDraftInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.create");
      if (encounter.status === "cancelled") {
        throw new ClinicError(409, "cannot write a note on a cancelled encounter");
      }
      const current = await tx.findCurrentNote(principal.organizationId, encounter.id);
      const now = new Date();
      if (!current) {
        const note: ClinicalNoteRecord = {
          id: randomUUID(),
          organizationId: principal.organizationId,
          encounterId: encounter.id,
          patientId: encounter.patientId,
          authorUserId: principal.userId,
          status: "draft",
          content: input.content as ClinicalNoteContent,
          noteVersion: 1,
          supersedesId: null,
          amendmentReason: null,
          signedAt: null,
          signedByUserId: null,
          version: 1,
          createdAt: now,
          updatedAt: now,
        };
        try {
          await tx.createClinicalNote(note);
        } catch (error) {
          if (error instanceof ClinicStoreConflict) {
            throw new ClinicError(409, error.message, { code: "draft_note_exists" });
          }
          throw error;
        }
        await auditClinical(
          tx,
          principal,
          {
            facilityId: encounter.facilityId,
            action: "clinical_note.draft_created",
            entityType: "clinical_note",
            entityId: note.id,
            after: { encounterId: encounter.id },
          },
          meta,
        );
        return { note: this.publicNote(note) };
      }
      if (current.status !== "draft") {
        throw new ClinicError(
          409,
          "note is signed; use the amend endpoint to create a new version",
          { code: "note_signed" },
        );
      }
      const merged = { ...current.content, ...input.content };
      const updated = await tx.updateClinicalNoteDraft(
        principal.organizationId,
        current.id,
        input.version,
        merged,
      );
      if (!updated) {
        throw new ClinicError(409, "note was changed by someone else; reload and retry", {
          code: "version_conflict",
          currentVersion: current.version,
        });
      }
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "clinical_note.draft_saved",
          entityType: "clinical_note",
          entityId: updated.id,
          after: { encounterId: encounter.id, version: updated.version },
        },
        meta,
      );
      return { note: this.publicNote(updated) };
    });
  }

  async signNote(
    principal: Principal,
    encounterId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.finalize");
      const current = await tx.findCurrentNote(principal.organizationId, encounter.id);
      if (!current) throw new ClinicError(404, "no note exists for this encounter");
      if (current.status !== "draft") {
        throw new ClinicError(409, "note is already signed", { code: "note_signed" });
      }
      const now = new Date();
      const signed =
        (await tx.updateClinicalNote(principal.organizationId, current.id, {
          status: "final",
          signedAt: now,
          signedByUserId: principal.userId,
        })) ?? current;
      if (inputChiefComplaint(signed.content) && !encounter.chiefComplaint) {
        await tx.updateEncounter(principal.organizationId, encounter.id, {
          chiefComplaint: signed.content.chiefComplaint ?? null,
        });
      }
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "clinical_note.signed",
          entityType: "clinical_note",
          entityId: signed.id,
          after: { encounterId: encounter.id, noteVersion: signed.noteVersion },
        },
        meta,
      );
      return { note: this.publicNote(signed) };
    });
  }

  /** Amend a signed note: new signed version, original preserved. */
  async amendNote(
    principal: Principal,
    encounterId: string,
    input: ClinicalNoteAmendInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(tx, principal, encounterId, "encounters.finalize");
      const current = await tx.findCurrentNote(principal.organizationId, encounter.id);
      if (!current || current.status !== "final") {
        throw new ClinicError(409, "only a signed note can be amended", {
          code: "note_not_signed",
        });
      }
      if (current.authorUserId !== principal.userId && !isMedicalLeadership(principal)) {
        throw new ClinicError(
          403,
          "only the note author, medical director or owner can amend this note",
          { code: "amendment_not_allowed" },
        );
      }
      const now = new Date();
      const amended: ClinicalNoteRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        encounterId: encounter.id,
        patientId: encounter.patientId,
        authorUserId: principal.userId,
        status: "final",
        content: { ...current.content, ...input.content },
        noteVersion: current.noteVersion + 1,
        supersedesId: current.id,
        amendmentReason: input.reason,
        signedAt: now,
        signedByUserId: principal.userId,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      await tx.createClinicalNote(amended);
      await tx.updateClinicalNote(principal.organizationId, current.id, {
        status: "superseded",
      });
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "clinical_note.amended",
          entityType: "clinical_note",
          entityId: amended.id,
          after: {
            encounterId: encounter.id,
            supersedesId: current.id,
            noteVersion: amended.noteVersion,
            reason: input.reason,
          },
        },
        meta,
      );
      return { note: this.publicNote(amended) };
    });
  }

  /* Prescriptions -------------------------------------------------- */

  private buildItems(
    principal: Principal,
    prescriptionId: string,
    inputs: PrescriptionItemInput[],
  ): PrescriptionItemRecord[] {
    return inputs.map((item, index) => ({
      id: randomUUID(),
      organizationId: principal.organizationId,
      prescriptionId,
      medicineName: item.medicineName,
      genericName: item.genericName ?? null,
      strength: item.strength ?? null,
      dosageForm: item.dosageForm ?? null,
      dose: item.dose,
      route: item.route,
      frequencyCode: item.frequencyCode,
      frequencyText: item.frequencyText ?? null,
      durationDays: item.durationDays ?? null,
      quantity: item.quantity ?? computeQuantity(item.frequencyCode, item.durationDays),
      foodTiming: item.foodTiming,
      instructions: item.instructions ?? null,
      sortOrder: index,
    }));
  }

  private async assertAllergyConfirmed(
    tx: ClinicStore,
    principal: Principal,
    patientId: string,
    items: Array<{ medicineName: string; genericName?: string | null }>,
    confirmed: boolean,
  ): Promise<AllergyWarning[]> {
    const allergies = await tx.listAllergies(principal.organizationId, patientId);
    const warnings = findAllergyWarnings(items, allergies);
    if (warnings.length > 0 && !confirmed) {
      throw new ClinicError(
        409,
        "prescription item matches a recorded patient allergy; confirm the warning to proceed",
        { code: "allergy_warning", warnings },
      );
    }
    return warnings;
  }

  async createPrescription(
    principal: Principal,
    input: PrescriptionCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const encounter = await this.loadEncounter(
        tx,
        principal,
        input.encounterId,
        "prescriptions.create",
      );
      if (encounter.status === "cancelled") {
        throw new ClinicError(409, "cannot prescribe on a cancelled encounter");
      }
      const warnings = await this.assertAllergyConfirmed(
        tx,
        principal,
        encounter.patientId,
        input.items,
        input.confirmAllergyWarning,
      );
      const now = new Date();
      const prescription: PrescriptionRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: encounter.facilityId,
        encounterId: encounter.id,
        patientId: encounter.patientId,
        practitionerId: encounter.practitionerId,
        status: "draft",
        prescriptionNumber: null,
        prescriptionVersion: 1,
        supersedesId: null,
        amendmentReason: null,
        advice: input.advice ?? null,
        followUpDate: input.followUpDate ?? null,
        allergyWarningConfirmed: warnings.length > 0 && input.confirmAllergyWarning,
        signedAt: null,
        signedByUserId: null,
        createdByUserId: principal.userId,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      const items = this.buildItems(principal, prescription.id, input.items);
      await tx.createPrescription(prescription, items);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: encounter.facilityId,
          action: "prescription.draft_created",
          entityType: "prescription",
          entityId: prescription.id,
          after: {
            encounterId: encounter.id,
            itemCount: items.length,
            allergyWarnings: warnings.length,
          },
        },
        meta,
      );
      return {
        prescription: this.publicPrescription(prescription, items),
        allergyWarnings: warnings,
      };
    });
  }

  private async loadPrescription(
    tx: ClinicStore,
    principal: Principal,
    prescriptionId: string,
    permissions: Permission[],
  ): Promise<PrescriptionRecord> {
    const prescription = await tx.findPrescription(principal.organizationId, prescriptionId);
    if (!prescription) throw new ClinicError(404, "prescription not found");
    requireAnyClinicalPermission(principal, permissions, prescription.facilityId);
    return prescription;
  }

  async getPrescription(
    principal: Principal,
    prescriptionId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const prescription = await this.loadPrescription(tx, principal, prescriptionId, [
        "encounters.read",
        "prescriptions.create",
        "prescriptions.sign",
      ]);
      const items = await tx.listPrescriptionItems(principal.organizationId, prescription.id);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: prescription.facilityId,
          action: "prescription.read",
          entityType: "prescription",
          entityId: prescription.id,
          after: { status: prescription.status },
        },
        meta,
      );
      return { prescription: this.publicPrescription(prescription, items) };
    });
  }

  async listPrescriptions(
    principal: Principal,
    query: PrescriptionListQuery,
  ): Promise<Record<string, unknown>> {
    requireAnyClinicalPermission(principal, [
      "encounters.read",
      "prescriptions.create",
      "prescriptions.sign",
    ]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const prescriptions = await tx.listPrescriptions({
        organizationId: principal.organizationId,
        patientId: query.patientId,
        encounterId: query.encounterId,
        status: query.status,
      });
      const items = [];
      for (const prescription of prescriptions) {
        const prescriptionItems = await tx.listPrescriptionItems(
          principal.organizationId,
          prescription.id,
        );
        items.push(this.publicPrescription(prescription, prescriptionItems));
      }
      return { items };
    });
  }

  async updatePrescriptionDraft(
    principal: Principal,
    prescriptionId: string,
    input: PrescriptionUpdateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const prescription = await this.loadPrescription(tx, principal, prescriptionId, [
        "prescriptions.create",
      ]);
      if (prescription.status !== "draft") {
        throw new ClinicError(
          409,
          "signed prescriptions cannot be edited; use the amend endpoint",
          { code: "prescription_signed" },
        );
      }
      const effectiveItems =
        input.items ?? (await tx.listPrescriptionItems(principal.organizationId, prescription.id));
      const warnings = await this.assertAllergyConfirmed(
        tx,
        principal,
        prescription.patientId,
        effectiveItems,
        input.confirmAllergyWarning,
      );
      const updated = await tx.updatePrescriptionDraft(
        principal.organizationId,
        prescription.id,
        input.version,
        {
          ...("advice" in input ? { advice: input.advice ?? null } : {}),
          ...("followUpDate" in input ? { followUpDate: input.followUpDate ?? null } : {}),
          allergyWarningConfirmed:
            prescription.allergyWarningConfirmed ||
            (warnings.length > 0 && input.confirmAllergyWarning),
        },
        input.items ? this.buildItems(principal, prescription.id, input.items) : null,
      );
      if (!updated) {
        throw new ClinicError(409, "prescription was changed by someone else; reload and retry", {
          code: "version_conflict",
          currentVersion: prescription.version,
        });
      }
      const items = await tx.listPrescriptionItems(principal.organizationId, prescription.id);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: prescription.facilityId,
          action: "prescription.draft_saved",
          entityType: "prescription",
          entityId: prescription.id,
          after: { version: updated.version, allergyWarnings: warnings.length },
        },
        meta,
      );
      return {
        prescription: this.publicPrescription(updated, items),
        allergyWarnings: warnings,
      };
    });
  }

  async signPrescription(
    principal: Principal,
    prescriptionId: string,
    confirmAllergyWarning: boolean,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const prescription = await this.loadPrescription(tx, principal, prescriptionId, [
        "prescriptions.sign",
      ]);
      if (prescription.status !== "draft") {
        throw new ClinicError(409, `prescription is already ${prescription.status}`, {
          code: "prescription_not_draft",
        });
      }
      const items = await tx.listPrescriptionItems(principal.organizationId, prescription.id);
      if (items.length === 0) {
        throw new ClinicError(409, "cannot sign a prescription with no medication items");
      }
      // Allergies may have been recorded after the draft was made.
      const warnings = await this.assertAllergyConfirmed(
        tx,
        principal,
        prescription.patientId,
        items,
        confirmAllergyWarning || prescription.allergyWarningConfirmed,
      );
      const number = formatPrescriptionNumber(
        await tx.allocatePrescriptionNumberValue(principal.organizationId),
      );
      const now = new Date();
      const signed =
        (await tx.updatePrescription(principal.organizationId, prescription.id, {
          status: "signed",
          prescriptionNumber: number,
          signedAt: now,
          signedByUserId: principal.userId,
          allergyWarningConfirmed:
            prescription.allergyWarningConfirmed || (warnings.length > 0 && confirmAllergyWarning),
        })) ?? prescription;
      await auditClinical(
        tx,
        principal,
        {
          facilityId: prescription.facilityId,
          action: "prescription.signed",
          entityType: "prescription",
          entityId: prescription.id,
          after: { prescriptionNumber: number, allergyWarnings: warnings.length },
        },
        meta,
      );
      return {
        prescription: this.publicPrescription(signed, items),
        allergyWarnings: warnings,
      };
    });
  }

  /** Amend a signed prescription: new signed version under the same
   *  prescription number; the original stays retrievable. */
  async amendPrescription(
    principal: Principal,
    prescriptionId: string,
    input: PrescriptionAmendInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const original = await this.loadPrescription(tx, principal, prescriptionId, [
        "prescriptions.sign",
      ]);
      if (original.status !== "signed") {
        throw new ClinicError(409, "only a signed prescription can be amended", {
          code: "prescription_not_signed",
        });
      }
      if (
        original.signedByUserId !== principal.userId &&
        original.createdByUserId !== principal.userId &&
        !isMedicalLeadership(principal)
      ) {
        throw new ClinicError(
          403,
          "only the prescriber, medical director or owner can amend this prescription",
          { code: "amendment_not_allowed" },
        );
      }
      const originalItems = await tx.listPrescriptionItems(principal.organizationId, original.id);
      const effectiveItems = input.items ?? originalItems;
      const warnings = await this.assertAllergyConfirmed(
        tx,
        principal,
        original.patientId,
        effectiveItems,
        input.confirmAllergyWarning,
      );
      const now = new Date();
      const amended: PrescriptionRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: original.facilityId,
        encounterId: original.encounterId,
        patientId: original.patientId,
        practitionerId: original.practitionerId,
        status: "signed",
        prescriptionNumber: original.prescriptionNumber,
        prescriptionVersion: original.prescriptionVersion + 1,
        supersedesId: original.id,
        amendmentReason: input.reason,
        advice: "advice" in input ? (input.advice ?? null) : original.advice,
        followUpDate:
          "followUpDate" in input ? (input.followUpDate ?? null) : original.followUpDate,
        allergyWarningConfirmed: warnings.length > 0 && input.confirmAllergyWarning,
        signedAt: now,
        signedByUserId: principal.userId,
        createdByUserId: principal.userId,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      const items = input.items
        ? this.buildItems(principal, amended.id, input.items)
        : originalItems.map((item) => ({
            ...item,
            id: randomUUID(),
            prescriptionId: amended.id,
          }));
      await tx.createPrescription(amended, items);
      await tx.updatePrescription(principal.organizationId, original.id, { status: "amended" });
      await auditClinical(
        tx,
        principal,
        {
          facilityId: original.facilityId,
          action: "prescription.amended",
          entityType: "prescription",
          entityId: amended.id,
          after: {
            prescriptionNumber: amended.prescriptionNumber,
            prescriptionVersion: amended.prescriptionVersion,
            supersedesId: original.id,
            reason: input.reason,
          },
        },
        meta,
      );
      return {
        prescription: this.publicPrescription(amended, items),
        allergyWarnings: warnings,
      };
    });
  }

  async cancelPrescriptionDraft(
    principal: Principal,
    prescriptionId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const prescription = await this.loadPrescription(tx, principal, prescriptionId, [
        "prescriptions.create",
      ]);
      if (prescription.status !== "draft") {
        throw new ClinicError(409, "only a draft prescription can be cancelled", {
          code: "prescription_not_draft",
        });
      }
      const cancelled =
        (await tx.updatePrescription(principal.organizationId, prescription.id, {
          status: "cancelled",
        })) ?? prescription;
      await auditClinical(
        tx,
        principal,
        {
          facilityId: prescription.facilityId,
          action: "prescription.draft_cancelled",
          entityType: "prescription",
          entityId: prescription.id,
        },
        meta,
      );
      const items = await tx.listPrescriptionItems(principal.organizationId, prescription.id);
      return { prescription: this.publicPrescription(cancelled, items) };
    });
  }

  async listPrescriptionVersions(
    principal: Principal,
    prescriptionId: string,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const prescription = await this.loadPrescription(tx, principal, prescriptionId, [
        "encounters.read",
        "prescriptions.create",
        "prescriptions.sign",
      ]);
      if (!prescription.prescriptionNumber) {
        const items = await tx.listPrescriptionItems(principal.organizationId, prescription.id);
        return { items: [this.publicPrescription(prescription, items)] };
      }
      const versions = await tx.listPrescriptionVersions(
        principal.organizationId,
        prescription.prescriptionNumber,
      );
      const items = [];
      for (const version of versions) {
        const versionItems = await tx.listPrescriptionItems(principal.organizationId, version.id);
        items.push(this.publicPrescription(version, versionItems));
      }
      return { items };
    });
  }

  /** Structured print/export payload for the app to render as PDF.
   *  Data only; no PDF is generated here. */
  async prescriptionPrintData(
    principal: Principal,
    prescriptionId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const prescription = await this.loadPrescription(tx, principal, prescriptionId, [
        "encounters.read",
        "prescriptions.create",
        "prescriptions.sign",
      ]);
      if (!["signed", "amended"].includes(prescription.status)) {
        throw new ClinicError(409, "only a signed prescription can be printed", {
          code: "prescription_not_signed",
        });
      }
      const [organization, facility, patient, practitioner, credentials, items, encounter] =
        await Promise.all([
          tx.findOrganization(principal.organizationId),
          tx.findFacility(principal.organizationId, prescription.facilityId),
          tx.findPatient(principal.organizationId, prescription.patientId),
          tx.findPractitioner(principal.organizationId, prescription.practitionerId),
          tx.listCredentials(principal.organizationId, prescription.practitionerId),
          tx.listPrescriptionItems(principal.organizationId, prescription.id),
          prescription.encounterId
            ? tx.findEncounter(principal.organizationId, prescription.encounterId)
            : Promise.resolve(null),
        ]);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: prescription.facilityId,
          action: "prescription.read",
          entityType: "prescription",
          entityId: prescription.id,
          after: { print: true, prescriptionNumber: prescription.prescriptionNumber },
        },
        meta,
      );
      return {
        printData: {
          clinic: {
            organizationName: organization?.name ?? null,
            facilityName: facility?.name ?? null,
            addressLine: facility?.addressLine ?? null,
            city: facility?.city ?? null,
            phone: facility?.phone ?? null,
            timezone: facility?.timezone ?? organization?.timezone ?? null,
          },
          patient: patient
            ? {
                patientNumber: patient.patientNumber,
                fullName: patient.fullName,
                dateOfBirth: patient.dateOfBirth,
                sex: patient.sex,
                phone: patient.phone,
              }
            : null,
          practitioner: practitioner
            ? {
                fullName: practitioner.fullName,
                title: practitioner.title,
                specialty: practitioner.specialty,
                registrationNumber: practitioner.registrationNumber,
                credentials: credentials.map((c) => ({
                  credentialType: c.credentialType,
                  credentialNumber: c.credentialNumber,
                  issuingAuthority: c.issuingAuthority,
                  verified: c.verified,
                })),
              }
            : null,
          prescription: {
            prescriptionNumber: prescription.prescriptionNumber,
            prescriptionVersion: prescription.prescriptionVersion,
            status: prescription.status,
            signedAt: prescription.signedAt,
            chiefComplaint: encounter?.chiefComplaint ?? null,
            advice: prescription.advice,
            followUpDate: prescription.followUpDate,
            items: this.publicPrescription(prescription, items)["items"],
          },
          signatureBlock: {
            practitionerName: practitioner
              ? `${practitioner.title ? `${practitioner.title} ` : ""}${practitioner.fullName}`
              : null,
            registrationNumber: practitioner?.registrationNumber ?? null,
            signedAt: prescription.signedAt,
          },
          generatedAt: new Date(),
        },
      };
    });
  }
}

function inputChiefComplaint(content: ClinicalNoteRecord["content"]): boolean {
  return Boolean(content.chiefComplaint);
}
