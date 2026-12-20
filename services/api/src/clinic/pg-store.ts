import type { AuditEvent } from "../auth/store";
import type { PgQueryable } from "../auth/pg-store";
import { applyTenantContext } from "../db/tenant-context";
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
  type AppointmentStatus,
  type QueueEntryRecord,
  type QueueEntryStatus,
  type QueueRecord,
  type ReminderRecord,
  type RoomRef,
} from "./store";

type Row = Record<string, unknown>;
const str = (row: Row, key: string): string => String(row[key]);
const strOrNull = (row: Row, key: string): string | null =>
  row[key] === null || row[key] === undefined ? null : String(row[key]);
const numOrNull = (row: Row, key: string): number | null =>
  row[key] === null || row[key] === undefined ? null : Number(row[key]);
const dateStr = (row: Row, key: string): string | null => {
  const value = row[key];
  if (value === null || value === undefined) return null;
  if (value instanceof Date) return value.toISOString().slice(0, 10);
  return String(value).slice(0, 10);
};
const timeStr = (row: Row, key: string): string | null => {
  const value = strOrNull(row, key);
  return value ? value.slice(0, 5) : null;
};

function mapPatient(row: Row): PatientRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    patientNumber: str(row, "patient_number"),
    fullName: str(row, "full_name"),
    dateOfBirth: dateStr(row, "date_of_birth"),
    sex: strOrNull(row, "sex"),
    bloodGroup: strOrNull(row, "blood_group"),
    phone: strOrNull(row, "phone"),
    email: strOrNull(row, "email"),
    addressLine: strOrNull(row, "address_line"),
    city: strOrNull(row, "city"),
    emergencyContactName: strOrNull(row, "emergency_contact_name"),
    emergencyContactPhone: strOrNull(row, "emergency_contact_phone"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapPractitioner(row: Row): PractitionerRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    userId: strOrNull(row, "user_id"),
    fullName: str(row, "full_name"),
    title: strOrNull(row, "title"),
    specialty: strOrNull(row, "specialty"),
    registrationNumber: strOrNull(row, "registration_number"),
    phone: strOrNull(row, "phone"),
    email: strOrNull(row, "email"),
    consultationFeeMinor: numOrNull(row, "consultation_fee_minor"),
    consultationFeeCurrency: strOrNull(row, "consultation_fee_currency"),
    status: str(row, "status"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapAppointment(row: Row): AppointmentRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    patientId: str(row, "patient_id"),
    practitionerId: str(row, "practitioner_id"),
    departmentId: strOrNull(row, "department_id"),
    roomId: strOrNull(row, "room_id"),
    status: str(row, "status") as AppointmentStatus,
    startsAt: new Date(row["starts_at"] as string),
    endsAt: new Date(row["ends_at"] as string),
    reasonCategory: str(row, "reason_category"),
    reasonDetail: strOrNull(row, "reason_detail"),
    source: str(row, "source"),
    priority: Number(row["priority"] ?? 0),
    idempotencyKey: strOrNull(row, "idempotency_key"),
    createdByUserId: strOrNull(row, "created_by_user_id"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapQueue(row: Row): QueueRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    practitionerId: strOrNull(row, "practitioner_id"),
    departmentId: strOrNull(row, "department_id"),
    roomId: strOrNull(row, "room_id"),
    serviceDate: dateStr(row, "service_date") ?? "",
    status: str(row, "status"),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapQueueEntry(row: Row): QueueEntryRecord {
  const ts = (key: string): Date | null =>
    row[key] === null || row[key] === undefined ? null : new Date(row[key] as string);
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    queueId: str(row, "queue_id"),
    patientId: str(row, "patient_id"),
    appointmentId: strOrNull(row, "appointment_id"),
    tokenNumber: Number(row["token_number"]),
    serviceDate: dateStr(row, "service_date") ?? "",
    status: str(row, "status") as QueueEntryStatus,
    priority: Number(row["priority"] ?? 0),
    checkedInAt: new Date(row["checked_in_at"] as string),
    calledAt: ts("called_at"),
    recallCount: Number(row["recall_count"] ?? 0),
    servingAt: ts("serving_at"),
    skippedAt: ts("skipped_at"),
    completedAt: ts("completed_at"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapReminder(row: Row): ReminderRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: strOrNull(row, "facility_id"),
    patientId: strOrNull(row, "recipient_patient_id"),
    appointmentId: strOrNull(row, "appointment_id"),
    channel: str(row, "channel"),
    status: str(row, "status"),
    templateCode: str(row, "template_code"),
    title: str(row, "title"),
    body: str(row, "body"),
    scheduledAt:
      row["scheduled_at"] === null || row["scheduled_at"] === undefined
        ? null
        : new Date(row["scheduled_at"] as string),
    dedupeKey: strOrNull(row, "dedupe_key"),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function isExclusionViolation(error: unknown): boolean {
  return (
    typeof error === "object" && error !== null && (error as { code?: string }).code === "23P01"
  );
}

function isUniqueViolation(error: unknown): boolean {
  return (
    typeof error === "object" && error !== null && (error as { code?: string }).code === "23505"
  );
}

/** PostgreSQL ClinicStore. All queries run inside withTenant()
 *  transactions so RLS scopes them; organization_id filters are
 *  kept as defence in depth. */
export class PgClinicStore implements ClinicStore {
  constructor(private readonly db: PgQueryable) {}

  async withTenant<T>(organizationId: string, work: (tx: ClinicStore) => Promise<T>): Promise<T> {
    const client = this.db.connect ? await this.db.connect() : null;
    const conn: PgQueryable = client ?? this.db;
    try {
      await conn.query("BEGIN");
      await applyTenantContext(conn, { organizationId });
      const result = await work(new PgClinicStore(conn));
      await conn.query("COMMIT");
      return result;
    } catch (error) {
      await conn.query("ROLLBACK").catch(() => undefined);
      throw error;
    } finally {
      client?.release();
    }
  }

  private async one(text: string, params: unknown[]): Promise<Row | null> {
    const result = await this.db.query(text, params);
    return result.rows[0] ?? null;
  }

  private async many(text: string, params: unknown[]): Promise<Row[]> {
    const result = await this.db.query(text, params);
    return result.rows;
  }

  async audit(event: AuditEvent): Promise<void> {
    await this.db.query(
      `INSERT INTO audit_logs
         (organization_id, facility_id, actor_user_id, action, entity_type,
          entity_id, after, ip_address, user_agent)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
      [
        event.organizationId,
        event.facilityId ?? null,
        event.actorUserId ?? null,
        event.action,
        event.entityType,
        event.entityId ?? null,
        event.after ? JSON.stringify(event.after) : null,
        event.ipAddress ?? null,
        event.userAgent ?? null,
      ],
    );
  }

  async listAuditActions(organizationId: string): Promise<string[]> {
    const rows = await this.many(
      "SELECT action FROM audit_logs WHERE organization_id = $1 ORDER BY created_at",
      [organizationId],
    );
    return rows.map((r) => str(r, "action"));
  }

  async findFacility(organizationId: string, facilityId: string): Promise<FacilityRef | null> {
    const row = await this.one(
      `SELECT id, organization_id, name, timezone, status FROM facilities
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, facilityId],
    );
    return row
      ? {
          id: str(row, "id"),
          organizationId: str(row, "organization_id"),
          name: str(row, "name"),
          timezone: str(row, "timezone"),
          status: str(row, "status"),
        }
      : null;
  }

  async departmentInFacility(
    organizationId: string,
    facilityId: string,
    departmentId: string,
  ): Promise<boolean> {
    const row = await this.one(
      `SELECT 1 AS ok FROM departments
       WHERE organization_id = $1 AND facility_id = $2 AND id = $3 AND deleted_at IS NULL`,
      [organizationId, facilityId, departmentId],
    );
    return row !== null;
  }

  async roomInFacility(
    organizationId: string,
    facilityId: string,
    roomId: string,
    departmentId?: string | null,
  ): Promise<boolean> {
    const row = await this.one(
      `SELECT 1 AS ok FROM rooms
       WHERE organization_id = $1 AND facility_id = $2 AND id = $3
         AND deleted_at IS NULL
         AND ($4::uuid IS NULL OR department_id = $4)`,
      [organizationId, facilityId, roomId, departmentId ?? null],
    );
    return row !== null;
  }

  async allocatePatientNumberValue(organizationId: string): Promise<number> {
    const row = await this.one(
      `INSERT INTO patient_number_sequences (organization_id, next_value)
       VALUES ($1, 2)
       ON CONFLICT (organization_id) DO UPDATE
         SET next_value = patient_number_sequences.next_value + 1,
             updated_at = now()
       RETURNING next_value - 1 AS allocated`,
      [organizationId],
    );
    return Number(row?.["allocated"]);
  }

  async createPatient(patient: PatientRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO patients
           (id, organization_id, patient_number, full_name, date_of_birth, sex,
            blood_group, phone, email, address_line, city,
            emergency_contact_name, emergency_contact_phone, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)`,
        [
          patient.id,
          patient.organizationId,
          patient.patientNumber,
          patient.fullName,
          patient.dateOfBirth,
          patient.sex,
          patient.bloodGroup,
          patient.phone,
          patient.email,
          patient.addressLine,
          patient.city,
          patient.emergencyContactName,
          patient.emergencyContactPhone,
          patient.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("patient number already exists in this organization");
      }
      throw error;
    }
  }

  async findPatient(organizationId: string, patientId: string): Promise<PatientRecord | null> {
    const row = await this.one(
      "SELECT * FROM patients WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL",
      [organizationId, patientId],
    );
    return row ? mapPatient(row) : null;
  }

  async updatePatient(
    organizationId: string,
    patientId: string,
    expectedVersion: number,
    patch: Partial<PatientRecord>,
  ): Promise<PatientRecord | null> {
    const row = await this.one(
      `UPDATE patients SET
         full_name = COALESCE($4, full_name),
         date_of_birth = CASE WHEN $5 THEN $6::date ELSE date_of_birth END,
         sex = CASE WHEN $7 THEN $8 ELSE sex END,
         blood_group = CASE WHEN $9 THEN $10 ELSE blood_group END,
         phone = CASE WHEN $11 THEN $12 ELSE phone END,
         email = CASE WHEN $13 THEN $14 ELSE email END,
         address_line = CASE WHEN $15 THEN $16 ELSE address_line END,
         city = CASE WHEN $17 THEN $18 ELSE city END,
         emergency_contact_name = CASE WHEN $19 THEN $20 ELSE emergency_contact_name END,
         emergency_contact_phone = CASE WHEN $21 THEN $22 ELSE emergency_contact_phone END,
         version = version + 1,
         updated_at = now()
       WHERE organization_id = $1 AND id = $2 AND version = $3 AND deleted_at IS NULL
       RETURNING *`,
      [
        organizationId,
        patientId,
        expectedVersion,
        patch.fullName ?? null,
        "dateOfBirth" in patch,
        patch.dateOfBirth ?? null,
        "sex" in patch,
        patch.sex ?? null,
        "bloodGroup" in patch,
        patch.bloodGroup ?? null,
        "phone" in patch,
        patch.phone ?? null,
        "email" in patch,
        patch.email ?? null,
        "addressLine" in patch,
        patch.addressLine ?? null,
        "city" in patch,
        patch.city ?? null,
        "emergencyContactName" in patch,
        patch.emergencyContactName ?? null,
        "emergencyContactPhone" in patch,
        patch.emergencyContactPhone ?? null,
      ],
    );
    return row ? mapPatient(row) : null;
  }

  async searchPatients(
    organizationId: string,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<{ items: PatientRecord[]; total: number }> {
    const q = query.trim();
    const digits = q.replace(/\D/g, "");
    const where = `
      organization_id = $1 AND deleted_at IS NULL AND (
        $2 = ''
        OR lower(full_name) LIKE '%' || lower($2) || '%'
        OR upper(patient_number) = upper($2)
        OR ($3 <> '' AND regexp_replace(COALESCE(phone, ''), '\\D', '', 'g') LIKE '%' || $3 || '%')
        OR EXISTS (
          SELECT 1 FROM patient_identifiers i
          WHERE i.organization_id = patients.organization_id
            AND i.patient_id = patients.id
            AND lower(i.identifier_value) = lower($2)
        )
      )`;
    const totalRow = await this.one(`SELECT count(*)::int AS total FROM patients WHERE ${where}`, [
      organizationId,
      q,
      digits.length >= 4 ? digits : "",
    ]);
    const rows = await this.many(
      `SELECT * FROM patients WHERE ${where}
       ORDER BY full_name, patient_number LIMIT $4 OFFSET $5`,
      [organizationId, q, digits.length >= 4 ? digits : "", pageSize, (page - 1) * pageSize],
    );
    return { items: rows.map(mapPatient), total: Number(totalRow?.["total"] ?? 0) };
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
    const phones = input.phones.map((p) => p.replace(/\D/g, "")).filter(Boolean);
    const rows = await this.many(
      `SELECT DISTINCT p.* FROM patients p
       WHERE p.organization_id = $1 AND p.deleted_at IS NULL AND (
         ($2::date IS NOT NULL AND p.date_of_birth = $2
           AND lower(trim(p.full_name)) = lower(trim($3)))
         OR regexp_replace(COALESCE(p.phone, ''), '\\D', '', 'g') = ANY($4::text[])
         OR EXISTS (
           SELECT 1 FROM patient_contacts c
           WHERE c.organization_id = p.organization_id AND c.patient_id = p.id
             AND regexp_replace(c.value, '\\D', '', 'g') = ANY($4::text[])
         )
         OR EXISTS (
           SELECT 1 FROM patient_identifiers i
           WHERE i.organization_id = p.organization_id AND i.patient_id = p.id
             AND i.identifier_value = ANY($5::text[])
         )
       )
       ORDER BY p.full_name LIMIT 20`,
      [organizationId, input.dateOfBirth, input.fullName, phones, input.identifierValues],
    );
    return rows.map(mapPatient);
  }

  async createContact(contact: PatientContactRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO patient_contacts
         (id, organization_id, patient_id, contact_type, value, is_primary)
       VALUES ($1,$2,$3,$4,$5,$6)`,
      [
        contact.id,
        contact.organizationId,
        contact.patientId,
        contact.contactType,
        contact.value,
        contact.isPrimary,
      ],
    );
  }

  async listContacts(organizationId: string, patientId: string): Promise<PatientContactRecord[]> {
    const rows = await this.many(
      `SELECT * FROM patient_contacts
       WHERE organization_id = $1 AND patient_id = $2 ORDER BY is_primary DESC, created_at`,
      [organizationId, patientId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      patientId: str(row, "patient_id"),
      contactType: str(row, "contact_type"),
      value: str(row, "value"),
      isPrimary: Boolean(row["is_primary"]),
    }));
  }

  async deleteContact(
    organizationId: string,
    patientId: string,
    contactId: string,
  ): Promise<boolean> {
    const row = await this.one(
      `DELETE FROM patient_contacts
       WHERE organization_id = $1 AND patient_id = $2 AND id = $3 RETURNING id`,
      [organizationId, patientId, contactId],
    );
    return row !== null;
  }

  async createIdentifier(identifier: PatientIdentifierRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO patient_identifiers
           (id, organization_id, patient_id, identifier_type, identifier_value, issuing_authority)
         VALUES ($1,$2,$3,$4,$5,$6)`,
        [
          identifier.id,
          identifier.organizationId,
          identifier.patientId,
          identifier.identifierType,
          identifier.identifierValue,
          identifier.issuingAuthority,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("identifier already registered in this organization");
      }
      throw error;
    }
  }

  async listIdentifiers(
    organizationId: string,
    patientId: string,
  ): Promise<PatientIdentifierRecord[]> {
    const rows = await this.many(
      `SELECT * FROM patient_identifiers
       WHERE organization_id = $1 AND patient_id = $2 ORDER BY created_at`,
      [organizationId, patientId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      patientId: str(row, "patient_id"),
      identifierType: str(row, "identifier_type"),
      identifierValue: str(row, "identifier_value"),
      issuingAuthority: strOrNull(row, "issuing_authority"),
    }));
  }

  async deleteIdentifier(
    organizationId: string,
    patientId: string,
    identifierId: string,
  ): Promise<boolean> {
    const row = await this.one(
      `DELETE FROM patient_identifiers
       WHERE organization_id = $1 AND patient_id = $2 AND id = $3 RETURNING id`,
      [organizationId, patientId, identifierId],
    );
    return row !== null;
  }

  async createAllergy(allergy: AllergyRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO patient_allergies
         (id, organization_id, patient_id, substance, reaction, severity, recorded_by_user_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7)`,
      [
        allergy.id,
        allergy.organizationId,
        allergy.patientId,
        allergy.substance,
        allergy.reaction,
        allergy.severity,
        allergy.recordedByUserId,
      ],
    );
  }

  async listAllergies(organizationId: string, patientId: string): Promise<AllergyRecord[]> {
    const rows = await this.many(
      `SELECT * FROM patient_allergies
       WHERE organization_id = $1 AND patient_id = $2 AND deleted_at IS NULL
       ORDER BY created_at`,
      [organizationId, patientId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      patientId: str(row, "patient_id"),
      substance: str(row, "substance"),
      reaction: strOrNull(row, "reaction"),
      severity: strOrNull(row, "severity"),
      recordedByUserId: strOrNull(row, "recorded_by_user_id"),
      createdAt: new Date(row["created_at"] as string),
    }));
  }

  async createCondition(condition: ConditionRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO patient_conditions
         (id, organization_id, patient_id, name, code, status, diagnosed_on, notes,
          recorded_by_user_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
      [
        condition.id,
        condition.organizationId,
        condition.patientId,
        condition.name,
        condition.code,
        condition.status,
        condition.diagnosedOn,
        condition.notes,
        condition.recordedByUserId,
      ],
    );
  }

  async listConditions(organizationId: string, patientId: string): Promise<ConditionRecord[]> {
    const rows = await this.many(
      `SELECT * FROM patient_conditions
       WHERE organization_id = $1 AND patient_id = $2 AND deleted_at IS NULL
       ORDER BY created_at`,
      [organizationId, patientId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      patientId: str(row, "patient_id"),
      name: str(row, "name"),
      code: strOrNull(row, "code"),
      status: str(row, "status"),
      diagnosedOn: dateStr(row, "diagnosed_on"),
      notes: strOrNull(row, "notes"),
      recordedByUserId: strOrNull(row, "recorded_by_user_id"),
      createdAt: new Date(row["created_at"] as string),
    }));
  }

  async createMedicalHistory(entry: MedicalHistoryRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO patient_medical_history
         (id, organization_id, patient_id, category, title, description, occurred_on,
          recorded_by_user_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [
        entry.id,
        entry.organizationId,
        entry.patientId,
        entry.category,
        entry.title,
        entry.description,
        entry.occurredOn,
        entry.recordedByUserId,
      ],
    );
  }

  async listMedicalHistory(
    organizationId: string,
    patientId: string,
  ): Promise<MedicalHistoryRecord[]> {
    const rows = await this.many(
      `SELECT * FROM patient_medical_history
       WHERE organization_id = $1 AND patient_id = $2 AND deleted_at IS NULL
       ORDER BY occurred_on NULLS LAST, created_at`,
      [organizationId, patientId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      patientId: str(row, "patient_id"),
      category: str(row, "category"),
      title: str(row, "title"),
      description: strOrNull(row, "description"),
      occurredOn: dateStr(row, "occurred_on"),
      recordedByUserId: strOrNull(row, "recorded_by_user_id"),
      createdAt: new Date(row["created_at"] as string),
    }));
  }

  async createDocument(document: PatientDocumentRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO documents
         (id, organization_id, facility_id, patient_id, document_type, title,
          storage_key, mime_type, size_bytes, checksum_sha256, uploaded_by_user_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
      [
        document.id,
        document.organizationId,
        document.facilityId,
        document.patientId,
        document.documentType,
        document.title,
        document.storageKey,
        document.mimeType,
        document.sizeBytes,
        document.checksumSha256,
        document.uploadedByUserId,
      ],
    );
  }

  private mapDocument(row: Row): PatientDocumentRecord {
    return {
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      facilityId: strOrNull(row, "facility_id"),
      patientId: str(row, "patient_id"),
      documentType: str(row, "document_type"),
      title: str(row, "title"),
      storageKey: str(row, "storage_key"),
      mimeType: str(row, "mime_type"),
      sizeBytes: Number(row["size_bytes"]),
      checksumSha256: strOrNull(row, "checksum_sha256"),
      uploadedByUserId: strOrNull(row, "uploaded_by_user_id"),
      createdAt: new Date(row["created_at"] as string),
    };
  }

  async listDocuments(organizationId: string, patientId: string): Promise<PatientDocumentRecord[]> {
    const rows = await this.many(
      `SELECT * FROM documents
       WHERE organization_id = $1 AND patient_id = $2 AND deleted_at IS NULL
       ORDER BY created_at DESC`,
      [organizationId, patientId],
    );
    return rows.map((row) => this.mapDocument(row));
  }

  async findDocument(
    organizationId: string,
    patientId: string,
    documentId: string,
  ): Promise<PatientDocumentRecord | null> {
    const row = await this.one(
      `SELECT * FROM documents
       WHERE organization_id = $1 AND patient_id = $2 AND id = $3 AND deleted_at IS NULL`,
      [organizationId, patientId, documentId],
    );
    return row ? this.mapDocument(row) : null;
  }

  async recordDocumentAccess(input: {
    organizationId: string;
    documentId: string;
    userId: string | null;
    action: string;
    ipAddress: string | null;
  }): Promise<void> {
    await this.db.query(
      `INSERT INTO document_access_logs
         (organization_id, document_id, user_id, action, ip_address)
       VALUES ($1,$2,$3,$4,$5)`,
      [input.organizationId, input.documentId, input.userId, input.action, input.ipAddress],
    );
  }

  async listDocumentAccessActions(organizationId: string, documentId: string): Promise<string[]> {
    const rows = await this.many(
      `SELECT action FROM document_access_logs
       WHERE organization_id = $1 AND document_id = $2 ORDER BY created_at`,
      [organizationId, documentId],
    );
    return rows.map((r) => str(r, "action"));
  }

  async createPractitioner(practitioner: PractitionerRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO practitioners
           (id, organization_id, user_id, full_name, title, specialty,
            registration_number, phone, email, consultation_fee_minor,
            consultation_fee_currency, status, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)`,
        [
          practitioner.id,
          practitioner.organizationId,
          practitioner.userId,
          practitioner.fullName,
          practitioner.title,
          practitioner.specialty,
          practitioner.registrationNumber,
          practitioner.phone,
          practitioner.email,
          practitioner.consultationFeeMinor,
          practitioner.consultationFeeCurrency,
          practitioner.status,
          practitioner.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("registration number already exists in this organization");
      }
      throw error;
    }
  }

  async findPractitioner(
    organizationId: string,
    practitionerId: string,
  ): Promise<PractitionerRecord | null> {
    const row = await this.one(
      "SELECT * FROM practitioners WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL",
      [organizationId, practitionerId],
    );
    return row ? mapPractitioner(row) : null;
  }

  async listPractitioners(
    organizationId: string,
    query: string,
    page: number,
    pageSize: number,
  ): Promise<{ items: PractitionerRecord[]; total: number }> {
    const q = query.trim();
    const where = `
      organization_id = $1 AND deleted_at IS NULL AND (
        $2 = ''
        OR lower(full_name) LIKE '%' || lower($2) || '%'
        OR lower(COALESCE(specialty, '')) LIKE '%' || lower($2) || '%'
        OR lower(COALESCE(registration_number, '')) = lower($2)
      )`;
    const totalRow = await this.one(
      `SELECT count(*)::int AS total FROM practitioners WHERE ${where}`,
      [organizationId, q],
    );
    const rows = await this.many(
      `SELECT * FROM practitioners WHERE ${where}
       ORDER BY full_name LIMIT $3 OFFSET $4`,
      [organizationId, q, pageSize, (page - 1) * pageSize],
    );
    return { items: rows.map(mapPractitioner), total: Number(totalRow?.["total"] ?? 0) };
  }

  async updatePractitioner(
    organizationId: string,
    practitionerId: string,
    expectedVersion: number,
    patch: Partial<PractitionerRecord>,
  ): Promise<PractitionerRecord | null> {
    try {
      const row = await this.one(
        `UPDATE practitioners SET
           full_name = COALESCE($4, full_name),
           title = CASE WHEN $5 THEN $6 ELSE title END,
           specialty = CASE WHEN $7 THEN $8 ELSE specialty END,
           registration_number = CASE WHEN $9 THEN $10 ELSE registration_number END,
           phone = CASE WHEN $11 THEN $12 ELSE phone END,
           email = CASE WHEN $13 THEN $14 ELSE email END,
           consultation_fee_minor = CASE WHEN $15 THEN $16 ELSE consultation_fee_minor END,
           consultation_fee_currency = CASE WHEN $17 THEN $18 ELSE consultation_fee_currency END,
           status = COALESCE($19, status),
           version = version + 1,
           updated_at = now()
         WHERE organization_id = $1 AND id = $2 AND version = $3 AND deleted_at IS NULL
         RETURNING *`,
        [
          organizationId,
          practitionerId,
          expectedVersion,
          patch.fullName ?? null,
          "title" in patch,
          patch.title ?? null,
          "specialty" in patch,
          patch.specialty ?? null,
          "registrationNumber" in patch,
          patch.registrationNumber ?? null,
          "phone" in patch,
          patch.phone ?? null,
          "email" in patch,
          patch.email ?? null,
          "consultationFeeMinor" in patch,
          patch.consultationFeeMinor ?? null,
          "consultationFeeCurrency" in patch,
          patch.consultationFeeCurrency ?? null,
          patch.status ?? null,
        ],
      );
      return row ? mapPractitioner(row) : null;
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("registration number already exists in this organization");
      }
      throw error;
    }
  }

  async createCredential(credential: CredentialRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO practitioner_credentials
           (id, organization_id, practitioner_id, credential_type, credential_number,
            issuing_authority, issued_on, expires_on, verified)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
        [
          credential.id,
          credential.organizationId,
          credential.practitionerId,
          credential.credentialType,
          credential.credentialNumber,
          credential.issuingAuthority,
          credential.issuedOn,
          credential.expiresOn,
          credential.verified,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("credential already recorded for this practitioner");
      }
      throw error;
    }
  }

  async listCredentials(
    organizationId: string,
    practitionerId: string,
  ): Promise<CredentialRecord[]> {
    const rows = await this.many(
      `SELECT * FROM practitioner_credentials
       WHERE organization_id = $1 AND practitioner_id = $2 AND deleted_at IS NULL
       ORDER BY created_at`,
      [organizationId, practitionerId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      practitionerId: str(row, "practitioner_id"),
      credentialType: str(row, "credential_type"),
      credentialNumber: str(row, "credential_number"),
      issuingAuthority: strOrNull(row, "issuing_authority"),
      issuedOn: dateStr(row, "issued_on"),
      expiresOn: dateStr(row, "expires_on"),
      verified: Boolean(row["verified"]),
    }));
  }

  async deleteCredential(
    organizationId: string,
    practitionerId: string,
    credentialId: string,
  ): Promise<boolean> {
    const row = await this.one(
      `UPDATE practitioner_credentials SET deleted_at = now(), updated_at = now()
       WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3
         AND deleted_at IS NULL RETURNING id`,
      [organizationId, practitionerId, credentialId],
    );
    return row !== null;
  }

  private mapAssignment(row: Row): AssignmentRecord {
    return {
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      practitionerId: str(row, "practitioner_id"),
      facilityId: str(row, "facility_id"),
      departmentId: strOrNull(row, "department_id"),
      roomId: strOrNull(row, "room_id"),
      isPrimary: Boolean(row["is_primary"]),
    };
  }

  async createAssignment(assignment: AssignmentRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO practitioner_facilities
           (id, organization_id, practitioner_id, facility_id, department_id, room_id, is_primary)
         VALUES ($1,$2,$3,$4,$5,$6,$7)`,
        [
          assignment.id,
          assignment.organizationId,
          assignment.practitionerId,
          assignment.facilityId,
          assignment.departmentId,
          assignment.roomId,
          assignment.isPrimary,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("practitioner is already assigned to this facility");
      }
      throw error;
    }
  }

  async listAssignments(
    organizationId: string,
    practitionerId: string,
  ): Promise<AssignmentRecord[]> {
    const rows = await this.many(
      `SELECT * FROM practitioner_facilities
       WHERE organization_id = $1 AND practitioner_id = $2
       ORDER BY is_primary DESC, created_at`,
      [organizationId, practitionerId],
    );
    return rows.map((row) => this.mapAssignment(row));
  }

  async findAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
  ): Promise<AssignmentRecord | null> {
    const row = await this.one(
      `SELECT * FROM practitioner_facilities
       WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3`,
      [organizationId, practitionerId, assignmentId],
    );
    return row ? this.mapAssignment(row) : null;
  }

  async updateAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
    patch: Partial<AssignmentRecord>,
  ): Promise<AssignmentRecord | null> {
    const row = await this.one(
      `UPDATE practitioner_facilities SET
         department_id = CASE WHEN $4 THEN $5 ELSE department_id END,
         room_id = CASE WHEN $6 THEN $7 ELSE room_id END,
         is_primary = COALESCE($8, is_primary),
         updated_at = now()
       WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3
       RETURNING *`,
      [
        organizationId,
        practitionerId,
        assignmentId,
        "departmentId" in patch,
        patch.departmentId ?? null,
        "roomId" in patch,
        patch.roomId ?? null,
        patch.isPrimary ?? null,
      ],
    );
    return row ? this.mapAssignment(row) : null;
  }

  async deleteAssignment(
    organizationId: string,
    practitionerId: string,
    assignmentId: string,
  ): Promise<boolean> {
    const row = await this.one(
      `DELETE FROM practitioner_facilities
       WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3 RETURNING id`,
      [organizationId, practitionerId, assignmentId],
    );
    return row !== null;
  }

  private mapAvailability(row: Row): AvailabilityRecord {
    return {
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      practitionerId: str(row, "practitioner_id"),
      facilityId: str(row, "facility_id"),
      dayOfWeek: Number(row["day_of_week"]),
      startsAt: timeStr(row, "starts_at") ?? "00:00",
      endsAt: timeStr(row, "ends_at") ?? "00:00",
      slotMinutes: Number(row["slot_minutes"]),
      maxPatients: numOrNull(row, "max_patients"),
      effectiveFrom: dateStr(row, "effective_from"),
      effectiveTo: dateStr(row, "effective_to"),
    };
  }

  async createAvailability(availability: AvailabilityRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO practitioner_availability
         (id, organization_id, practitioner_id, facility_id, day_of_week,
          starts_at, ends_at, slot_minutes, max_patients, effective_from, effective_to)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
      [
        availability.id,
        availability.organizationId,
        availability.practitionerId,
        availability.facilityId,
        availability.dayOfWeek,
        availability.startsAt,
        availability.endsAt,
        availability.slotMinutes,
        availability.maxPatients,
        availability.effectiveFrom,
        availability.effectiveTo,
      ],
    );
  }

  async listAvailability(
    organizationId: string,
    practitionerId: string,
    facilityId?: string,
  ): Promise<AvailabilityRecord[]> {
    const rows = await this.many(
      `SELECT * FROM practitioner_availability
       WHERE organization_id = $1 AND practitioner_id = $2 AND deleted_at IS NULL
         AND ($3::uuid IS NULL OR facility_id = $3)
       ORDER BY day_of_week, starts_at`,
      [organizationId, practitionerId, facilityId ?? null],
    );
    return rows.map((row) => this.mapAvailability(row));
  }

  async updateAvailability(
    organizationId: string,
    practitionerId: string,
    availabilityId: string,
    patch: Partial<AvailabilityRecord>,
  ): Promise<AvailabilityRecord | null> {
    const row = await this.one(
      `UPDATE practitioner_availability SET
         starts_at = COALESCE($4::time, starts_at),
         ends_at = COALESCE($5::time, ends_at),
         slot_minutes = COALESCE($6, slot_minutes),
         max_patients = CASE WHEN $7 THEN $8 ELSE max_patients END,
         effective_from = CASE WHEN $9 THEN $10::date ELSE effective_from END,
         effective_to = CASE WHEN $11 THEN $12::date ELSE effective_to END,
         updated_at = now()
       WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3
         AND deleted_at IS NULL
       RETURNING *`,
      [
        organizationId,
        practitionerId,
        availabilityId,
        patch.startsAt ?? null,
        patch.endsAt ?? null,
        patch.slotMinutes ?? null,
        "maxPatients" in patch,
        patch.maxPatients ?? null,
        "effectiveFrom" in patch,
        patch.effectiveFrom ?? null,
        "effectiveTo" in patch,
        patch.effectiveTo ?? null,
      ],
    );
    return row ? this.mapAvailability(row) : null;
  }

  async deleteAvailability(
    organizationId: string,
    practitionerId: string,
    availabilityId: string,
  ): Promise<boolean> {
    const row = await this.one(
      `UPDATE practitioner_availability SET deleted_at = now(), updated_at = now()
       WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3
         AND deleted_at IS NULL RETURNING id`,
      [organizationId, practitionerId, availabilityId],
    );
    return row !== null;
  }

  async createException(exception: ExceptionRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO practitioner_exceptions
         (id, organization_id, practitioner_id, facility_id, kind,
          starts_on, ends_on, starts_at, ends_at, reason)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
      [
        exception.id,
        exception.organizationId,
        exception.practitionerId,
        exception.facilityId,
        exception.kind,
        exception.startsOn,
        exception.endsOn,
        exception.startsAt,
        exception.endsAt,
        exception.reason,
      ],
    );
  }

  async listExceptions(organizationId: string, practitionerId: string): Promise<ExceptionRecord[]> {
    const rows = await this.many(
      `SELECT * FROM practitioner_exceptions
       WHERE organization_id = $1 AND practitioner_id = $2 AND deleted_at IS NULL
       ORDER BY starts_on, starts_at NULLS FIRST`,
      [organizationId, practitionerId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      practitionerId: str(row, "practitioner_id"),
      facilityId: strOrNull(row, "facility_id"),
      kind: str(row, "kind") as ExceptionRecord["kind"],
      startsOn: dateStr(row, "starts_on") ?? "",
      endsOn: dateStr(row, "ends_on") ?? "",
      startsAt: timeStr(row, "starts_at"),
      endsAt: timeStr(row, "ends_at"),
      reason: strOrNull(row, "reason"),
    }));
  }

  async deleteException(
    organizationId: string,
    practitionerId: string,
    exceptionId: string,
  ): Promise<boolean> {
    const row = await this.one(
      `UPDATE practitioner_exceptions SET deleted_at = now(), updated_at = now()
       WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3
         AND deleted_at IS NULL RETURNING id`,
      [organizationId, practitionerId, exceptionId],
    );
    return row !== null;
  }

  private mapCapacityRule(row: Row): CapacityRuleRecord {
    return {
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      practitionerId: str(row, "practitioner_id"),
      facilityId: strOrNull(row, "facility_id"),
      maxPerSession: numOrNull(row, "max_per_session"),
      maxPerDay: numOrNull(row, "max_per_day"),
      effectiveFrom: dateStr(row, "effective_from"),
      effectiveTo: dateStr(row, "effective_to"),
    };
  }

  async upsertCapacityRule(rule: CapacityRuleRecord): Promise<CapacityRuleRecord> {
    const existing = await this.one(
      `SELECT * FROM practitioner_capacity_rules
       WHERE organization_id = $1 AND practitioner_id = $2
         AND facility_id IS NOT DISTINCT FROM $3 AND deleted_at IS NULL`,
      [rule.organizationId, rule.practitionerId, rule.facilityId],
    );
    if (existing) {
      const row = await this.one(
        `UPDATE practitioner_capacity_rules SET
           max_per_session = $2, max_per_day = $3,
           effective_from = $4, effective_to = $5, updated_at = now()
         WHERE id = $1 RETURNING *`,
        [
          str(existing, "id"),
          rule.maxPerSession,
          rule.maxPerDay,
          rule.effectiveFrom,
          rule.effectiveTo,
        ],
      );
      return this.mapCapacityRule(row!);
    }
    const row = await this.one(
      `INSERT INTO practitioner_capacity_rules
         (id, organization_id, practitioner_id, facility_id, max_per_session,
          max_per_day, effective_from, effective_to)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING *`,
      [
        rule.id,
        rule.organizationId,
        rule.practitionerId,
        rule.facilityId,
        rule.maxPerSession,
        rule.maxPerDay,
        rule.effectiveFrom,
        rule.effectiveTo,
      ],
    );
    return this.mapCapacityRule(row!);
  }

  async listCapacityRules(
    organizationId: string,
    practitionerId: string,
  ): Promise<CapacityRuleRecord[]> {
    const rows = await this.many(
      `SELECT * FROM practitioner_capacity_rules
       WHERE organization_id = $1 AND practitioner_id = $2 AND deleted_at IS NULL
       ORDER BY facility_id NULLS FIRST, created_at`,
      [organizationId, practitionerId],
    );
    return rows.map((row) => this.mapCapacityRule(row));
  }

  async findRoom(organizationId: string, roomId: string): Promise<RoomRef | null> {
    const row = await this.one(
      `SELECT id, organization_id, facility_id, department_id, name FROM rooms
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, roomId],
    );
    return row
      ? {
          id: str(row, "id"),
          organizationId: str(row, "organization_id"),
          facilityId: str(row, "facility_id"),
          departmentId: strOrNull(row, "department_id"),
          name: str(row, "name"),
        }
      : null;
  }

  async createAppointment(appointment: AppointmentRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO appointments
           (id, organization_id, facility_id, patient_id, practitioner_id,
            department_id, room_id, status, starts_at, ends_at,
            reason_category, reason_detail, source, priority,
            idempotency_key, created_by_user_id, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)`,
        [
          appointment.id,
          appointment.organizationId,
          appointment.facilityId,
          appointment.patientId,
          appointment.practitionerId,
          appointment.departmentId,
          appointment.roomId,
          appointment.status,
          appointment.startsAt.toISOString(),
          appointment.endsAt.toISOString(),
          appointment.reasonCategory,
          appointment.reasonDetail,
          appointment.source,
          appointment.priority,
          appointment.idempotencyKey,
          appointment.createdByUserId,
          appointment.version,
        ],
      );
    } catch (error) {
      if (isExclusionViolation(error)) {
        throw new ClinicStoreConflict("practitioner already has an appointment in this time");
      }
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("idempotency key already used");
      }
      throw error;
    }
  }

  async findAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<AppointmentRecord | null> {
    const row = await this.one(
      `SELECT * FROM appointments
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, appointmentId],
    );
    return row ? mapAppointment(row) : null;
  }

  async findAppointmentByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<AppointmentRecord | null> {
    const row = await this.one(
      `SELECT * FROM appointments
       WHERE organization_id = $1 AND idempotency_key = $2 AND deleted_at IS NULL`,
      [organizationId, idempotencyKey],
    );
    return row ? mapAppointment(row) : null;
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
    const rows = await this.many(
      `SELECT * FROM appointments
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR facility_id = $2)
         AND ($3::uuid IS NULL OR practitioner_id = $3)
         AND ($4::uuid IS NULL OR patient_id = $4)
         AND ($5::text IS NULL OR status::text = $5)
         AND ($6::timestamptz IS NULL OR ends_at > $6)
         AND ($7::timestamptz IS NULL OR starts_at < $7)
       ORDER BY starts_at
       LIMIT 1000`,
      [
        input.organizationId,
        input.facilityId ?? null,
        input.practitionerId ?? null,
        input.patientId ?? null,
        input.status ?? null,
        input.fromUtc?.toISOString() ?? null,
        input.toUtc?.toISOString() ?? null,
      ],
    );
    return rows.map(mapAppointment);
  }

  async updateAppointment(
    organizationId: string,
    appointmentId: string,
    patch: Partial<AppointmentRecord>,
  ): Promise<AppointmentRecord | null> {
    try {
      const row = await this.one(
        `UPDATE appointments SET
           status = COALESCE($3, status),
           starts_at = COALESCE($4, starts_at),
           ends_at = COALESCE($5, ends_at),
           department_id = CASE WHEN $6 THEN $7 ELSE department_id END,
           room_id = CASE WHEN $8 THEN $9 ELSE room_id END,
           priority = COALESCE($10, priority),
           version = version + 1,
           updated_at = now()
         WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL
         RETURNING *`,
        [
          organizationId,
          appointmentId,
          patch.status ?? null,
          patch.startsAt?.toISOString() ?? null,
          patch.endsAt?.toISOString() ?? null,
          "departmentId" in patch,
          patch.departmentId ?? null,
          "roomId" in patch,
          patch.roomId ?? null,
          patch.priority ?? null,
        ],
      );
      return row ? mapAppointment(row) : null;
    } catch (error) {
      if (isExclusionViolation(error)) {
        throw new ClinicStoreConflict("practitioner already has an appointment in this time");
      }
      throw error;
    }
  }

  async createAppointmentHistory(entry: AppointmentHistoryRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO appointment_status_history
         (id, organization_id, appointment_id, from_status, to_status,
          changed_by_user_id, note, metadata)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [
        entry.id,
        entry.organizationId,
        entry.appointmentId,
        entry.fromStatus,
        entry.toStatus,
        entry.changedByUserId,
        entry.note,
        entry.metadata ? JSON.stringify(entry.metadata) : null,
      ],
    );
  }

  async listAppointmentHistory(
    organizationId: string,
    appointmentId: string,
  ): Promise<AppointmentHistoryRecord[]> {
    const rows = await this.many(
      `SELECT * FROM appointment_status_history
       WHERE organization_id = $1 AND appointment_id = $2
       ORDER BY created_at, id`,
      [organizationId, appointmentId],
    );
    return rows.map((row) => ({
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      appointmentId: str(row, "appointment_id"),
      fromStatus: strOrNull(row, "from_status") as AppointmentStatus | null,
      toStatus: str(row, "to_status") as AppointmentStatus,
      changedByUserId: strOrNull(row, "changed_by_user_id"),
      note: strOrNull(row, "note"),
      metadata:
        row["metadata"] === null || row["metadata"] === undefined
          ? null
          : typeof row["metadata"] === "string"
            ? (JSON.parse(row["metadata"]) as Record<string, unknown>)
            : (row["metadata"] as Record<string, unknown>),
      createdAt: new Date(row["created_at"] as string),
    }));
  }

  async countPatientNoShows(organizationId: string, patientId: string): Promise<number> {
    const row = await this.one(
      `SELECT count(*)::int AS total FROM appointments
       WHERE organization_id = $1 AND patient_id = $2
         AND status = 'no_show' AND deleted_at IS NULL`,
      [organizationId, patientId],
    );
    return Number(row?.["total"] ?? 0);
  }

  async findQueue(input: {
    organizationId: string;
    facilityId: string;
    practitionerId: string;
    serviceDate: string;
  }): Promise<QueueRecord | null> {
    const row = await this.one(
      `SELECT * FROM queues
       WHERE organization_id = $1 AND facility_id = $2
         AND practitioner_id = $3 AND service_date = $4::date`,
      [input.organizationId, input.facilityId, input.practitionerId, input.serviceDate],
    );
    return row ? mapQueue(row) : null;
  }

  async findQueueById(organizationId: string, queueId: string): Promise<QueueRecord | null> {
    const row = await this.one("SELECT * FROM queues WHERE organization_id = $1 AND id = $2", [
      organizationId,
      queueId,
    ]);
    return row ? mapQueue(row) : null;
  }

  async createQueue(queue: QueueRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO queues
           (id, organization_id, facility_id, practitioner_id, department_id,
            room_id, service_date, status)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
        [
          queue.id,
          queue.organizationId,
          queue.facilityId,
          queue.practitionerId,
          queue.departmentId,
          queue.roomId,
          queue.serviceDate,
          queue.status,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("queue already exists for this practitioner and day");
      }
      throw error;
    }
  }

  async listQueues(input: {
    organizationId: string;
    facilityId: string;
    practitionerId?: string;
    serviceDate: string;
  }): Promise<QueueRecord[]> {
    const rows = await this.many(
      `SELECT * FROM queues
       WHERE organization_id = $1 AND facility_id = $2 AND service_date = $3::date
         AND ($4::uuid IS NULL OR practitioner_id = $4)
       ORDER BY created_at`,
      [input.organizationId, input.facilityId, input.serviceDate, input.practitionerId ?? null],
    );
    return rows.map(mapQueue);
  }

  async allocateTokenNumber(organizationId: string, queueId: string): Promise<number> {
    const row = await this.one(
      `INSERT INTO queue_token_sequences (organization_id, queue_id, next_value)
       VALUES ($1, $2, 2)
       ON CONFLICT (organization_id, queue_id) DO UPDATE
         SET next_value = queue_token_sequences.next_value + 1,
             updated_at = now()
       RETURNING next_value - 1 AS allocated`,
      [organizationId, queueId],
    );
    return Number(row?.["allocated"]);
  }

  async createQueueEntry(entry: QueueEntryRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO queue_entries
           (id, organization_id, facility_id, queue_id, patient_id, appointment_id,
            token_number, service_date, status, priority, checked_in_at, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
        [
          entry.id,
          entry.organizationId,
          entry.facilityId,
          entry.queueId,
          entry.patientId,
          entry.appointmentId,
          entry.tokenNumber,
          entry.serviceDate,
          entry.status,
          entry.priority,
          entry.checkedInAt.toISOString(),
          entry.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict(
          "token number already used or appointment already checked in",
        );
      }
      throw error;
    }
  }

  async findQueueEntry(organizationId: string, entryId: string): Promise<QueueEntryRecord | null> {
    const row = await this.one(
      "SELECT * FROM queue_entries WHERE organization_id = $1 AND id = $2",
      [organizationId, entryId],
    );
    return row ? mapQueueEntry(row) : null;
  }

  async findActiveEntryForAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<QueueEntryRecord | null> {
    const row = await this.one(
      `SELECT * FROM queue_entries
       WHERE organization_id = $1 AND appointment_id = $2
         AND status IN ('waiting', 'called', 'serving', 'skipped')`,
      [organizationId, appointmentId],
    );
    return row ? mapQueueEntry(row) : null;
  }

  async listQueueEntries(organizationId: string, queueId: string): Promise<QueueEntryRecord[]> {
    const rows = await this.many(
      `SELECT * FROM queue_entries
       WHERE organization_id = $1 AND queue_id = $2
       ORDER BY token_number`,
      [organizationId, queueId],
    );
    return rows.map(mapQueueEntry);
  }

  async updateQueueEntry(
    organizationId: string,
    entryId: string,
    patch: Partial<QueueEntryRecord>,
  ): Promise<QueueEntryRecord | null> {
    const row = await this.one(
      `UPDATE queue_entries SET
         status = COALESCE($3, status),
         priority = COALESCE($4, priority),
         called_at = CASE WHEN $5 THEN $6 ELSE called_at END,
         recall_count = COALESCE($7, recall_count),
         serving_at = CASE WHEN $8 THEN $9 ELSE serving_at END,
         skipped_at = CASE WHEN $10 THEN $11 ELSE skipped_at END,
         completed_at = CASE WHEN $12 THEN $13 ELSE completed_at END,
         version = version + 1,
         updated_at = now()
       WHERE organization_id = $1 AND id = $2
       RETURNING *`,
      [
        organizationId,
        entryId,
        patch.status ?? null,
        patch.priority ?? null,
        "calledAt" in patch,
        patch.calledAt?.toISOString() ?? null,
        patch.recallCount ?? null,
        "servingAt" in patch,
        patch.servingAt?.toISOString() ?? null,
        "skippedAt" in patch,
        patch.skippedAt?.toISOString() ?? null,
        "completedAt" in patch,
        patch.completedAt?.toISOString() ?? null,
      ],
    );
    return row ? mapQueueEntry(row) : null;
  }

  async createReminder(reminder: ReminderRecord): Promise<boolean> {
    const row = await this.one(
      `INSERT INTO notifications
         (id, organization_id, facility_id, recipient_patient_id, appointment_id,
          channel, status, template_code, title, body, payload,
          scheduled_at, dedupe_key)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)
       ON CONFLICT (organization_id, dedupe_key)
         WHERE dedupe_key IS NOT NULL DO NOTHING
       RETURNING id`,
      [
        reminder.id,
        reminder.organizationId,
        reminder.facilityId,
        reminder.patientId,
        reminder.appointmentId,
        reminder.channel,
        reminder.status,
        reminder.templateCode,
        reminder.title,
        reminder.body,
        JSON.stringify({ appointmentId: reminder.appointmentId }),
        reminder.scheduledAt?.toISOString() ?? null,
        reminder.dedupeKey,
      ],
    );
    return row !== null;
  }

  async listReminders(organizationId: string, appointmentId: string): Promise<ReminderRecord[]> {
    const rows = await this.many(
      `SELECT * FROM notifications
       WHERE organization_id = $1 AND appointment_id = $2
       ORDER BY scheduled_at NULLS LAST, created_at`,
      [organizationId, appointmentId],
    );
    return rows.map(mapReminder);
  }

  async cancelScheduledReminders(organizationId: string, appointmentId: string): Promise<number> {
    const rows = await this.many(
      `UPDATE notifications SET status = 'cancelled', updated_at = now()
       WHERE organization_id = $1 AND appointment_id = $2 AND status = 'scheduled'
       RETURNING id`,
      [organizationId, appointmentId],
    );
    return rows.length;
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
    const row = await this.one(
      `SELECT count(*)::int AS total FROM appointments
       WHERE organization_id = $1 AND practitioner_id = $2 AND facility_id = $3
         AND deleted_at IS NULL
         AND status NOT IN ('cancelled', 'no_show')
         AND (starts_at AT TIME ZONE $5)::date = $4::date
         AND ($6::time IS NULL OR (starts_at AT TIME ZONE $5)::time >= $6)
         AND ($7::time IS NULL OR (starts_at AT TIME ZONE $5)::time < $7)`,
      [
        input.organizationId,
        input.practitionerId,
        input.facilityId,
        input.serviceDate,
        input.timezone,
        input.startsAt ?? null,
        input.endsAt ?? null,
      ],
    );
    return Number(row?.["total"] ?? 0);
  }
}
