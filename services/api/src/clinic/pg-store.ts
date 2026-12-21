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

const tsOrNull = (row: Row, key: string): Date | null =>
  row[key] === null || row[key] === undefined ? null : new Date(row[key] as string);

function mapEncounter(row: Row): EncounterRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    patientId: str(row, "patient_id"),
    practitionerId: str(row, "practitioner_id"),
    appointmentId: strOrNull(row, "appointment_id"),
    queueEntryId: strOrNull(row, "queue_entry_id"),
    status: str(row, "status") as EncounterRecord["status"],
    chiefComplaint: strOrNull(row, "chief_complaint"),
    startedAt: new Date(row["started_at"] as string),
    completedAt: tsOrNull(row, "completed_at"),
    cancelledAt: tsOrNull(row, "cancelled_at"),
    cancelReason: strOrNull(row, "cancel_reason"),
    createdByUserId: strOrNull(row, "created_by_user_id"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapObservation(row: Row): ObservationRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    encounterId: str(row, "encounter_id"),
    patientId: str(row, "patient_id"),
    setId: strOrNull(row, "observation_set_id") ?? str(row, "id"),
    code: str(row, "code"),
    display: str(row, "display"),
    valueNumber: numOrNull(row, "value_number"),
    valueText: strOrNull(row, "value_text"),
    unit: strOrNull(row, "unit"),
    recordedByUserId: strOrNull(row, "recorded_by_user_id"),
    recordedAt: new Date(row["recorded_at"] as string),
  };
}

function mapClinicalNote(row: Row): ClinicalNoteRecord {
  const content = row["content"];
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    encounterId: str(row, "encounter_id"),
    patientId: str(row, "patient_id"),
    authorUserId: strOrNull(row, "author_user_id"),
    status: str(row, "status") as ClinicalNoteRecord["status"],
    content:
      content === null || content === undefined
        ? {}
        : typeof content === "string"
          ? (JSON.parse(content) as ClinicalNoteContentRecord)
          : (content as ClinicalNoteContentRecord),
    noteVersion: Number(row["note_version"]),
    supersedesId: strOrNull(row, "supersedes_id"),
    amendmentReason: strOrNull(row, "amendment_reason"),
    signedAt: tsOrNull(row, "signed_at"),
    signedByUserId: strOrNull(row, "signed_by_user_id"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapPrescription(row: Row): PrescriptionRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    encounterId: strOrNull(row, "encounter_id"),
    patientId: str(row, "patient_id"),
    practitionerId: str(row, "practitioner_id"),
    status: str(row, "status") as PrescriptionRecord["status"],
    prescriptionNumber: strOrNull(row, "prescription_number"),
    prescriptionVersion: Number(row["prescription_version"] ?? 1),
    supersedesId: strOrNull(row, "supersedes_id"),
    amendmentReason: strOrNull(row, "amendment_reason"),
    advice: strOrNull(row, "advice"),
    followUpDate: dateStr(row, "follow_up_date"),
    allergyWarningConfirmed: row["allergy_warning_confirmed"] === true,
    signedAt: tsOrNull(row, "signed_at"),
    signedByUserId: strOrNull(row, "signed_by_user_id"),
    createdByUserId: strOrNull(row, "created_by_user_id"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapPrescriptionItem(row: Row): PrescriptionItemRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    prescriptionId: str(row, "prescription_id"),
    medicineName: str(row, "medicine_name"),
    genericName: strOrNull(row, "generic_name"),
    strength: strOrNull(row, "strength"),
    dosageForm: strOrNull(row, "dosage_form"),
    dose: str(row, "dose_instruction"),
    route: strOrNull(row, "route") ?? "oral",
    frequencyCode: strOrNull(row, "frequency_code") ?? "",
    frequencyText: strOrNull(row, "frequency_text"),
    durationDays: numOrNull(row, "duration_days"),
    quantity: numOrNull(row, "quantity"),
    foodTiming: strOrNull(row, "food_timing") ?? "any_time",
    instructions: strOrNull(row, "notes"),
    sortOrder: Number(row["sort_order"] ?? 0),
  };
}

function mapDiagnosticCatalog(row: Row): DiagnosticCatalogRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    code: str(row, "code"),
    name: str(row, "name"),
    category: strOrNull(row, "category"),
    specimenType: strOrNull(row, "specimen_type"),
    priceMinor: Number(row["price_minor"]),
    currency: str(row, "currency"),
    referenceRange: strOrNull(row, "reference_range"),
    turnaroundHours: numOrNull(row, "turnaround_hours"),
    status: str(row, "status"),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapDiagnosticOrder(row: Row): DiagnosticOrderRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    patientId: str(row, "patient_id"),
    encounterId: strOrNull(row, "encounter_id"),
    practitionerId: strOrNull(row, "ordered_by_practitioner_id"),
    orderedByUserId: strOrNull(row, "ordered_by_user_id"),
    status: str(row, "status") as DiagnosticOrderRecord["status"],
    priority: str(row, "priority"),
    clinicalIndication: strOrNull(row, "clinical_indication"),
    cancelReason: strOrNull(row, "cancel_reason"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapDiagnosticOrderItem(row: Row): DiagnosticOrderItemRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    orderId: str(row, "order_id"),
    catalogItemId: str(row, "catalog_item_id"),
    status: str(row, "status") as DiagnosticOrderItemRecord["status"],
    priceMinor: Number(row["price_minor"]),
    currency: str(row, "currency"),
    specimenId: strOrNull(row, "specimen_id"),
    collectedByUserId: strOrNull(row, "collected_by_user_id"),
    collectedAt: tsOrNull(row, "collected_at"),
    processingAt: tsOrNull(row, "processing_at"),
    completedAt: tsOrNull(row, "completed_at"),
    cancelReason: strOrNull(row, "cancel_reason"),
    version: Number(row["version"] ?? 1),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapDiagnosticResult(row: Row): DiagnosticResultRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    orderItemId: str(row, "order_item_id"),
    patientId: str(row, "patient_id"),
    resultStatus: str(row, "result_status") as DiagnosticResultRecord["resultStatus"],
    value: strOrNull(row, "result_value") ?? "",
    numericValue: numOrNull(row, "numeric_value"),
    unit: strOrNull(row, "result_unit"),
    referenceRange: strOrNull(row, "reference_range"),
    flag: (strOrNull(row, "flag") ?? "normal") as DiagnosticResultRecord["flag"],
    interpretation: strOrNull(row, "interpretation"),
    enteredByUserId: strOrNull(row, "entered_by_user_id"),
    enteredAt: tsOrNull(row, "entered_at"),
    authorizedByUserId: strOrNull(row, "authorized_by_user_id"),
    authorizedAt: tsOrNull(row, "authorized_at"),
    supersedesId: strOrNull(row, "supersedes_id"),
    amendmentReason: strOrNull(row, "amendment_reason"),
    resultVersion: Number(row["result_version"] ?? 1),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapNotification(row: Row): NotificationRecord {
  const payload = row["payload"];
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: strOrNull(row, "facility_id"),
    recipientUserId: strOrNull(row, "recipient_user_id"),
    patientId: strOrNull(row, "recipient_patient_id"),
    channel: str(row, "channel"),
    status: str(row, "status"),
    templateCode: str(row, "template_code"),
    title: str(row, "title"),
    body: str(row, "body"),
    payload:
      payload === null || payload === undefined
        ? {}
        : typeof payload === "string"
          ? (JSON.parse(payload) as Record<string, unknown>)
          : (payload as Record<string, unknown>),
    scheduledAt: tsOrNull(row, "scheduled_at"),
    dedupeKey: strOrNull(row, "dedupe_key"),
    createdAt: new Date(row["created_at"] as string),
  };
}

/* Phase 7 row mappers -------------------------------------------- */

function mapServiceCatalog(row: Row): ServiceCatalogRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: strOrNull(row, "facility_id"),
    code: str(row, "code"),
    name: str(row, "name"),
    category: str(row, "category"),
    priceMinor: Number(row["price_minor"]),
    currency: str(row, "currency"),
    taxRateBps: Number(row["tax_rate_bps"] ?? 0),
    diagnosticCatalogItemId: strOrNull(row, "diagnostic_catalog_item_id"),
    status: str(row, "status"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapInvoice(row: Row): InvoiceRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    patientId: str(row, "patient_id"),
    encounterId: strOrNull(row, "encounter_id"),
    appointmentId: strOrNull(row, "appointment_id"),
    practitionerId: strOrNull(row, "practitioner_id"),
    invoiceNumber: strOrNull(row, "invoice_number"),
    status: str(row, "status") as InvoiceRecord["status"],
    currency: str(row, "currency"),
    subtotalMinor: Number(row["subtotal_minor"]),
    discountMinor: Number(row["discount_minor"]),
    taxMinor: Number(row["tax_minor"]),
    totalMinor: Number(row["total_minor"]),
    adjustmentMinor: Number(row["adjustment_minor"] ?? 0),
    paidMinor: Number(row["paid_minor"] ?? 0),
    issuedAt: tsOrNull(row, "issued_at"),
    dueAt: tsOrNull(row, "due_at"),
    voidReason: strOrNull(row, "void_reason"),
    voidedAt: tsOrNull(row, "voided_at"),
    voidedByUserId: strOrNull(row, "voided_by_user_id"),
    createdByUserId: strOrNull(row, "created_by_user_id"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapInvoiceItem(row: Row): InvoiceItemRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    invoiceId: str(row, "invoice_id"),
    serviceCatalogItemId: strOrNull(row, "service_catalog_item_id"),
    description: str(row, "description"),
    category: str(row, "category"),
    quantity: Number(row["quantity"]),
    unitPriceMinor: Number(row["unit_price_minor"]),
    lineTotalMinor: Number(row["line_total_minor"]),
    discountMinor: Number(row["discount_minor"] ?? 0),
    taxRateBps: Number(row["tax_rate_bps"] ?? 0),
    taxMinor: Number(row["tax_minor"] ?? 0),
    currency: str(row, "currency"),
    sourceType: strOrNull(row, "source_type"),
    sourceId: strOrNull(row, "source_id"),
    sortOrder: Number(row["sort_order"] ?? 0),
    createdAt: new Date(row["created_at"] as string),
  };
}

function mapInvoiceAdjustment(row: Row): InvoiceAdjustmentRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    invoiceId: str(row, "invoice_id"),
    kind: str(row, "kind") as InvoiceAdjustmentRecord["kind"],
    amountMinor: Number(row["amount_minor"]),
    currency: str(row, "currency"),
    reason: str(row, "reason"),
    createdByUserId: strOrNull(row, "created_by_user_id"),
    createdAt: new Date(row["created_at"] as string),
  };
}

function mapPayment(row: Row): PaymentRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    invoiceId: str(row, "invoice_id"),
    patientId: str(row, "patient_id"),
    method: str(row, "method"),
    amountMinor: Number(row["amount_minor"]),
    currency: str(row, "currency"),
    reference: strOrNull(row, "reference"),
    idempotencyKey: strOrNull(row, "idempotency_key"),
    receivedByUserId: strOrNull(row, "received_by_user_id"),
    receivedAt: new Date(row["received_at"] as string),
    createdAt: new Date(row["created_at"] as string),
  };
}

function mapRefund(row: Row): RefundRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: strOrNull(row, "facility_id"),
    paymentId: strOrNull(row, "payment_id"),
    invoiceId: str(row, "invoice_id"),
    amountMinor: Number(row["amount_minor"]),
    currency: str(row, "currency"),
    reason: str(row, "reason"),
    status: str(row, "status") as RefundRecord["status"],
    method: str(row, "method"),
    returnReference: strOrNull(row, "return_reference"),
    requestedByUserId: strOrNull(row, "requested_by_user_id"),
    requestedAt: new Date(row["requested_at"] as string),
    approvedByUserId: strOrNull(row, "approved_by_user_id"),
    decidedAt: tsOrNull(row, "decided_at"),
    decisionNote: strOrNull(row, "decision_note"),
    refundedAt: tsOrNull(row, "refunded_at"),
    idempotencyKey: strOrNull(row, "idempotency_key"),
    version: Number(row["version"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function jsonObject(value: unknown): Record<string, unknown> {
  if (value === null || value === undefined) return {};
  if (typeof value === "string") return JSON.parse(value) as Record<string, unknown>;
  return value as Record<string, unknown>;
}

function mapNotificationFull(row: Row): NotificationFullRecord {
  return {
    ...mapNotification(row),
    appointmentId: strOrNull(row, "appointment_id"),
    attemptCount: Number(row["attempt_count"] ?? 0),
    maxAttempts: Number(row["max_attempts"] ?? 5),
    nextAttemptAt: tsOrNull(row, "next_attempt_at"),
    lastAttemptAt: tsOrNull(row, "last_attempt_at"),
    deliveredAt: tsOrNull(row, "delivered_at"),
    failureReason: strOrNull(row, "failure_reason"),
    recipientAddress: strOrNull(row, "recipient_address"),
    critical: row["critical"] === true,
    sentAt: tsOrNull(row, "sent_at"),
    readAt: tsOrNull(row, "read_at"),
    readByUserId: strOrNull(row, "read_by_user_id"),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapNotificationAttempt(row: Row): NotificationAttemptRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    notificationId: str(row, "notification_id"),
    attemptNumber: Number(row["attempt_number"]),
    status: str(row, "status"),
    provider: str(row, "provider"),
    error: strOrNull(row, "error"),
    attemptedAt: new Date(row["attempted_at"] as string),
  };
}

function mapNotificationPreference(row: Row): NotificationPreferenceRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    patientId: str(row, "patient_id"),
    channel: str(row, "channel"),
    optedOut: row["opted_out"] === true,
    updatedByUserId: strOrNull(row, "updated_by_user_id"),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapReportExportJob(row: Row): ReportExportJobRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: strOrNull(row, "facility_id"),
    requestedByUserId: strOrNull(row, "requested_by_user_id"),
    reportType: str(row, "report_type"),
    format: str(row, "format"),
    params: jsonObject(row["params"]),
    status: str(row, "status") as ReportExportJobRecord["status"],
    resultContent: strOrNull(row, "result_content"),
    resultSizeBytes: numOrNull(row, "result_size_bytes"),
    rowCount: numOrNull(row, "row_count"),
    error: strOrNull(row, "error"),
    createdAt: new Date(row["created_at"] as string),
    startedAt: tsOrNull(row, "started_at"),
    completedAt: tsOrNull(row, "completed_at"),
  };
}

function mapDataExportRequest(row: Row): DataExportRequestRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    patientId: strOrNull(row, "patient_id"),
    scope: str(row, "scope") as DataExportRequestRecord["scope"],
    status: str(row, "status") as DataExportRequestRecord["status"],
    reason: strOrNull(row, "reason"),
    requestedByUserId: strOrNull(row, "requested_by_user_id"),
    decidedByUserId: strOrNull(row, "decided_by_user_id"),
    decidedAt: tsOrNull(row, "decided_at"),
    decisionNote: strOrNull(row, "decision_note"),
    bundle:
      row["bundle"] === null || row["bundle"] === undefined ? null : jsonObject(row["bundle"]),
    createdAt: new Date(row["created_at"] as string),
    updatedAt: new Date(row["updated_at"] as string),
  };
}

function mapAuditLog(row: Row): AuditLogRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: strOrNull(row, "facility_id"),
    actorUserId: strOrNull(row, "actor_user_id"),
    action: str(row, "action"),
    entityType: str(row, "entity_type"),
    entityId: strOrNull(row, "entity_id"),
    after: row["after"] === null || row["after"] === undefined ? null : jsonObject(row["after"]),
    createdAt: new Date(row["created_at"] as string),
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
      `SELECT id, organization_id, name, timezone, status,
              address_line, city, phone FROM facilities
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
          addressLine: strOrNull(row, "address_line"),
          city: strOrNull(row, "city"),
          phone: strOrNull(row, "phone"),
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
    // Escape LIKE wildcards so a search for "%" cannot enumerate the
    // tenant's patients (Phase 10 review); value stays parameterized.
    const likeQ = q.replace(/[\\%_]/g, (ch) => `\\${ch}`);
    const digits = q.replace(/\D/g, "");
    const where = `
      organization_id = $1 AND deleted_at IS NULL AND (
        $2 = ''
        OR lower(full_name) LIKE '%' || lower($4) || '%' ESCAPE '\\'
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
      likeQ,
    ]);
    const rows = await this.many(
      `SELECT * FROM patients WHERE ${where}
       ORDER BY full_name, patient_number LIMIT $5 OFFSET $6`,
      [organizationId, q, digits.length >= 4 ? digits : "", likeQ, pageSize, (page - 1) * pageSize],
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
    return rows.map((row) => this.mapCredential(row));
  }

  private mapCredential(row: Row): CredentialRecord {
    return {
      id: str(row, "id"),
      organizationId: str(row, "organization_id"),
      practitionerId: str(row, "practitioner_id"),
      credentialType: str(row, "credential_type"),
      credentialNumber: str(row, "credential_number"),
      issuingAuthority: strOrNull(row, "issuing_authority"),
      issuedOn: dateStr(row, "issued_on"),
      expiresOn: dateStr(row, "expires_on"),
      verified: Boolean(row["verified"]),
    };
  }

  async updateCredential(
    organizationId: string,
    practitionerId: string,
    credentialId: string,
    patch: Omit<CredentialRecord, "id" | "organizationId" | "practitionerId">,
  ): Promise<CredentialRecord | null> {
    try {
      const row = await this.one(
        `UPDATE practitioner_credentials
            SET credential_type = $4, credential_number = $5,
                issuing_authority = $6, issued_on = $7, expires_on = $8,
                verified = $9, updated_at = now()
          WHERE organization_id = $1 AND practitioner_id = $2 AND id = $3
            AND deleted_at IS NULL RETURNING *`,
        [
          organizationId,
          practitionerId,
          credentialId,
          patch.credentialType,
          patch.credentialNumber,
          patch.issuingAuthority,
          patch.issuedOn,
          patch.expiresOn,
          patch.verified,
        ],
      );
      return row ? this.mapCredential(row) : null;
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("credential already recorded for this practitioner");
      }
      throw error;
    }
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

  /* Phase 6: consultation, prescription, diagnostics */

  /** Whitelisted dynamic patch; column names come from code, never input. */
  private async patchRow(
    table: string,
    organizationId: string,
    id: string,
    patch: Record<string, unknown>,
    columns: Record<string, string>,
    extraWhere = "",
    extraParams: unknown[] = [],
  ): Promise<Row | null> {
    const sets: string[] = [];
    const params: unknown[] = [organizationId, id, ...extraParams];
    for (const [field, column] of Object.entries(columns)) {
      if (!(field in patch)) continue;
      const value = patch[field];
      params.push(
        value instanceof Date
          ? value.toISOString()
          : value !== null && typeof value === "object"
            ? JSON.stringify(value)
            : value,
      );
      sets.push(`${column} = $${params.length}`);
    }
    if (sets.length === 0) {
      return this.one(
        `SELECT * FROM ${table} WHERE organization_id = $1 AND id = $2 ${extraWhere}`,
        params,
      );
    }
    sets.push("version = version + 1", "updated_at = now()");
    return this.one(
      `UPDATE ${table} SET ${sets.join(", ")}
       WHERE organization_id = $1 AND id = $2 ${extraWhere}
       RETURNING *`,
      params,
    );
  }

  async findOrganization(organizationId: string): Promise<OrganizationRef | null> {
    const row = await this.one(
      `SELECT id, name, timezone, default_currency FROM organizations
       WHERE id = $1 AND deleted_at IS NULL`,
      [organizationId],
    );
    return row
      ? {
          id: str(row, "id"),
          name: str(row, "name"),
          timezone: str(row, "timezone"),
          defaultCurrency: str(row, "default_currency"),
        }
      : null;
  }

  async createEncounter(encounter: EncounterRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO encounters
           (id, organization_id, facility_id, patient_id, practitioner_id,
            appointment_id, queue_entry_id, status, chief_complaint,
            started_at, completed_at, cancelled_at, cancel_reason,
            created_by_user_id, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)`,
        [
          encounter.id,
          encounter.organizationId,
          encounter.facilityId,
          encounter.patientId,
          encounter.practitionerId,
          encounter.appointmentId,
          encounter.queueEntryId,
          encounter.status,
          encounter.chiefComplaint,
          encounter.startedAt.toISOString(),
          encounter.completedAt?.toISOString() ?? null,
          encounter.cancelledAt?.toISOString() ?? null,
          encounter.cancelReason,
          encounter.createdByUserId,
          encounter.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("appointment already has an active encounter");
      }
      throw error;
    }
  }

  async findEncounter(
    organizationId: string,
    encounterId: string,
  ): Promise<EncounterRecord | null> {
    const row = await this.one(
      `SELECT * FROM encounters
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, encounterId],
    );
    return row ? mapEncounter(row) : null;
  }

  async findActiveEncounterForAppointment(
    organizationId: string,
    appointmentId: string,
  ): Promise<EncounterRecord | null> {
    const row = await this.one(
      `SELECT * FROM encounters
       WHERE organization_id = $1 AND appointment_id = $2
         AND status = 'in_progress' AND deleted_at IS NULL`,
      [organizationId, appointmentId],
    );
    return row ? mapEncounter(row) : null;
  }

  async listEncounters(input: {
    organizationId: string;
    patientId?: string;
    practitionerId?: string;
    facilityId?: string;
    status?: string;
    limit?: number;
  }): Promise<EncounterRecord[]> {
    const rows = await this.many(
      `SELECT * FROM encounters
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR patient_id = $2)
         AND ($3::uuid IS NULL OR practitioner_id = $3)
         AND ($4::uuid IS NULL OR facility_id = $4)
         AND ($5::text IS NULL OR status::text = $5)
       ORDER BY started_at DESC
       LIMIT $6`,
      [
        input.organizationId,
        input.patientId ?? null,
        input.practitionerId ?? null,
        input.facilityId ?? null,
        input.status ?? null,
        input.limit ?? 200,
      ],
    );
    return rows.map(mapEncounter);
  }

  async updateEncounter(
    organizationId: string,
    encounterId: string,
    patch: Partial<EncounterRecord>,
  ): Promise<EncounterRecord | null> {
    const row = await this.patchRow(
      "encounters",
      organizationId,
      encounterId,
      patch as Record<string, unknown>,
      {
        status: "status",
        chiefComplaint: "chief_complaint",
        completedAt: "completed_at",
        cancelledAt: "cancelled_at",
        cancelReason: "cancel_reason",
      },
      "AND deleted_at IS NULL",
    );
    return row ? mapEncounter(row) : null;
  }

  async createObservations(observations: ObservationRecord[]): Promise<void> {
    for (const observation of observations) {
      await this.db.query(
        `INSERT INTO observations
           (id, organization_id, encounter_id, patient_id, observation_set_id,
            code, display, value_text, value_number, unit,
            recorded_by_user_id, recorded_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
        [
          observation.id,
          observation.organizationId,
          observation.encounterId,
          observation.patientId,
          observation.setId,
          observation.code,
          observation.display,
          observation.valueText,
          observation.valueNumber === null ? null : String(observation.valueNumber),
          observation.unit,
          observation.recordedByUserId,
          observation.recordedAt.toISOString(),
        ],
      );
    }
  }

  async listObservations(
    organizationId: string,
    encounterId: string,
  ): Promise<ObservationRecord[]> {
    const rows = await this.many(
      `SELECT * FROM observations
       WHERE organization_id = $1 AND encounter_id = $2
       ORDER BY recorded_at, created_at`,
      [organizationId, encounterId],
    );
    return rows.map(mapObservation);
  }

  async createClinicalNote(note: ClinicalNoteRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO clinical_notes
           (id, organization_id, encounter_id, patient_id, author_user_id,
            note_type, status, content, note_version, supersedes_id,
            amendment_reason, signed_at, signed_by_user_id, version)
         VALUES ($1,$2,$3,$4,$5,'consultation',$6,$7,$8,$9,$10,$11,$12,$13)`,
        [
          note.id,
          note.organizationId,
          note.encounterId,
          note.patientId,
          note.authorUserId,
          note.status,
          JSON.stringify(note.content),
          note.noteVersion,
          note.supersedesId,
          note.amendmentReason,
          note.signedAt?.toISOString() ?? null,
          note.signedByUserId,
          note.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("encounter already has a draft note");
      }
      throw error;
    }
  }

  async findClinicalNote(
    organizationId: string,
    noteId: string,
  ): Promise<ClinicalNoteRecord | null> {
    const row = await this.one(
      "SELECT * FROM clinical_notes WHERE organization_id = $1 AND id = $2",
      [organizationId, noteId],
    );
    return row ? mapClinicalNote(row) : null;
  }

  async findCurrentNote(
    organizationId: string,
    encounterId: string,
  ): Promise<ClinicalNoteRecord | null> {
    const row = await this.one(
      `SELECT * FROM clinical_notes
       WHERE organization_id = $1 AND encounter_id = $2 AND status IN ('draft', 'final')
       ORDER BY CASE status WHEN 'draft' THEN 0 ELSE 1 END, note_version DESC
       LIMIT 1`,
      [organizationId, encounterId],
    );
    return row ? mapClinicalNote(row) : null;
  }

  async listClinicalNotes(
    organizationId: string,
    encounterId: string,
  ): Promise<ClinicalNoteRecord[]> {
    const rows = await this.many(
      `SELECT * FROM clinical_notes
       WHERE organization_id = $1 AND encounter_id = $2
       ORDER BY note_version, created_at`,
      [organizationId, encounterId],
    );
    return rows.map(mapClinicalNote);
  }

  async updateClinicalNoteDraft(
    organizationId: string,
    noteId: string,
    expectedVersion: number,
    content: ClinicalNoteContentRecord,
  ): Promise<ClinicalNoteRecord | null> {
    const row = await this.one(
      `UPDATE clinical_notes
       SET content = $3, version = version + 1, updated_at = now()
       WHERE organization_id = $1 AND id = $2 AND status = 'draft' AND version = $4
       RETURNING *`,
      [organizationId, noteId, JSON.stringify(content), expectedVersion],
    );
    return row ? mapClinicalNote(row) : null;
  }

  async updateClinicalNote(
    organizationId: string,
    noteId: string,
    patch: Partial<ClinicalNoteRecord>,
  ): Promise<ClinicalNoteRecord | null> {
    const row = await this.patchRow(
      "clinical_notes",
      organizationId,
      noteId,
      patch as Record<string, unknown>,
      {
        status: "status",
        content: "content",
        signedAt: "signed_at",
        signedByUserId: "signed_by_user_id",
        amendmentReason: "amendment_reason",
      },
    );
    return row ? mapClinicalNote(row) : null;
  }

  async allocatePrescriptionNumberValue(organizationId: string): Promise<number> {
    const row = await this.one(
      `INSERT INTO prescription_number_sequences (organization_id, next_value)
       VALUES ($1, 2)
       ON CONFLICT (organization_id) DO UPDATE
         SET next_value = prescription_number_sequences.next_value + 1,
             updated_at = now()
       RETURNING next_value - 1 AS allocated`,
      [organizationId],
    );
    return Number(row?.["allocated"]);
  }

  private async insertPrescriptionItems(items: PrescriptionItemRecord[]): Promise<void> {
    for (const item of items) {
      await this.db.query(
        `INSERT INTO prescription_items
           (id, organization_id, prescription_id, medicine_name, generic_name,
            strength, dosage_form, dose_instruction, route, frequency_code,
            frequency_text, duration_days, quantity, food_timing, notes, sort_order)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)`,
        [
          item.id,
          item.organizationId,
          item.prescriptionId,
          item.medicineName,
          item.genericName,
          item.strength,
          item.dosageForm,
          item.dose,
          item.route,
          item.frequencyCode,
          item.frequencyText,
          item.durationDays,
          item.quantity,
          item.foodTiming,
          item.instructions,
          item.sortOrder,
        ],
      );
    }
  }

  async createPrescription(
    prescription: PrescriptionRecord,
    items: PrescriptionItemRecord[],
  ): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO prescriptions
           (id, organization_id, facility_id, encounter_id, patient_id,
            practitioner_id, status, prescription_number, prescription_version,
            supersedes_id, amendment_reason, advice, follow_up_date,
            allergy_warning_confirmed, signed_at, signed_by_user_id,
            created_by_user_id, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)`,
        [
          prescription.id,
          prescription.organizationId,
          prescription.facilityId,
          prescription.encounterId,
          prescription.patientId,
          prescription.practitionerId,
          prescription.status,
          prescription.prescriptionNumber,
          prescription.prescriptionVersion,
          prescription.supersedesId,
          prescription.amendmentReason,
          prescription.advice,
          prescription.followUpDate,
          prescription.allergyWarningConfirmed,
          prescription.signedAt?.toISOString() ?? null,
          prescription.signedByUserId,
          prescription.createdByUserId,
          prescription.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("prescription number version already exists");
      }
      throw error;
    }
    await this.insertPrescriptionItems(items);
  }

  async findPrescription(
    organizationId: string,
    prescriptionId: string,
  ): Promise<PrescriptionRecord | null> {
    const row = await this.one(
      `SELECT * FROM prescriptions
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, prescriptionId],
    );
    return row ? mapPrescription(row) : null;
  }

  async listPrescriptions(input: {
    organizationId: string;
    patientId?: string;
    encounterId?: string;
    status?: string;
  }): Promise<PrescriptionRecord[]> {
    const rows = await this.many(
      `SELECT * FROM prescriptions
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR patient_id = $2)
         AND ($3::uuid IS NULL OR encounter_id = $3)
         AND ($4::text IS NULL OR status::text = $4)
       ORDER BY created_at DESC
       LIMIT 500`,
      [
        input.organizationId,
        input.patientId ?? null,
        input.encounterId ?? null,
        input.status ?? null,
      ],
    );
    return rows.map(mapPrescription);
  }

  async listPrescriptionItems(
    organizationId: string,
    prescriptionId: string,
  ): Promise<PrescriptionItemRecord[]> {
    const rows = await this.many(
      `SELECT * FROM prescription_items
       WHERE organization_id = $1 AND prescription_id = $2
       ORDER BY sort_order, created_at`,
      [organizationId, prescriptionId],
    );
    return rows.map(mapPrescriptionItem);
  }

  async updatePrescriptionDraft(
    organizationId: string,
    prescriptionId: string,
    expectedVersion: number,
    patch: Partial<PrescriptionRecord>,
    items: PrescriptionItemRecord[] | null,
  ): Promise<PrescriptionRecord | null> {
    const row = await this.patchRow(
      "prescriptions",
      organizationId,
      prescriptionId,
      patch as Record<string, unknown>,
      {
        advice: "advice",
        followUpDate: "follow_up_date",
        allergyWarningConfirmed: "allergy_warning_confirmed",
      },
      "AND status = 'draft' AND version = $3 AND deleted_at IS NULL",
      [expectedVersion],
    );
    if (!row) return null;
    if (items) {
      await this.db.query(
        "DELETE FROM prescription_items WHERE organization_id = $1 AND prescription_id = $2",
        [organizationId, prescriptionId],
      );
      await this.insertPrescriptionItems(items);
    }
    return mapPrescription(row);
  }

  async updatePrescription(
    organizationId: string,
    prescriptionId: string,
    patch: Partial<PrescriptionRecord>,
  ): Promise<PrescriptionRecord | null> {
    const row = await this.patchRow(
      "prescriptions",
      organizationId,
      prescriptionId,
      patch as Record<string, unknown>,
      {
        status: "status",
        prescriptionNumber: "prescription_number",
        signedAt: "signed_at",
        signedByUserId: "signed_by_user_id",
        allergyWarningConfirmed: "allergy_warning_confirmed",
      },
      "AND deleted_at IS NULL",
    );
    return row ? mapPrescription(row) : null;
  }

  async listPrescriptionVersions(
    organizationId: string,
    prescriptionNumber: string,
  ): Promise<PrescriptionRecord[]> {
    const rows = await this.many(
      `SELECT * FROM prescriptions
       WHERE organization_id = $1 AND prescription_number = $2 AND deleted_at IS NULL
       ORDER BY prescription_version`,
      [organizationId, prescriptionNumber],
    );
    return rows.map(mapPrescription);
  }

  async createDiagnosticCatalogItem(item: DiagnosticCatalogRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO diagnostic_catalog_items
           (id, organization_id, code, name, category, specimen_type,
            price_minor, currency, reference_range, turnaround_hours, status)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
        [
          item.id,
          item.organizationId,
          item.code,
          item.name,
          item.category,
          item.specimenType,
          item.priceMinor,
          item.currency,
          item.referenceRange,
          item.turnaroundHours,
          item.status,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("diagnostic catalog code already exists");
      }
      throw error;
    }
  }

  async findDiagnosticCatalogItem(
    organizationId: string,
    catalogItemId: string,
  ): Promise<DiagnosticCatalogRecord | null> {
    const row = await this.one(
      `SELECT * FROM diagnostic_catalog_items
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, catalogItemId],
    );
    return row ? mapDiagnosticCatalog(row) : null;
  }

  async listDiagnosticCatalogItems(input: {
    organizationId: string;
    query?: string;
    status?: string;
  }): Promise<DiagnosticCatalogRecord[]> {
    const rows = await this.many(
      `SELECT * FROM diagnostic_catalog_items
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::text IS NULL OR status = $2)
         AND ($3::text IS NULL OR code ILIKE '%' || $3 || '%'
              OR name ILIKE '%' || $3 || '%'
              OR COALESCE(category, '') ILIKE '%' || $3 || '%')
       ORDER BY code
       LIMIT 500`,
      [input.organizationId, input.status ?? null, input.query ?? null],
    );
    return rows.map(mapDiagnosticCatalog);
  }

  async updateDiagnosticCatalogItem(
    organizationId: string,
    catalogItemId: string,
    patch: Partial<DiagnosticCatalogRecord>,
  ): Promise<DiagnosticCatalogRecord | null> {
    // Catalog rows have no optimistic version column; patch directly.
    const sets: string[] = [];
    const params: unknown[] = [organizationId, catalogItemId];
    const columns: Record<string, string> = {
      name: "name",
      category: "category",
      specimenType: "specimen_type",
      priceMinor: "price_minor",
      currency: "currency",
      referenceRange: "reference_range",
      turnaroundHours: "turnaround_hours",
      status: "status",
    };
    for (const [field, column] of Object.entries(columns)) {
      if (!(field in patch)) continue;
      params.push((patch as Record<string, unknown>)[field]);
      sets.push(`${column} = $${params.length}`);
    }
    if (sets.length === 0) return this.findDiagnosticCatalogItem(organizationId, catalogItemId);
    sets.push("updated_at = now()");
    const row = await this.one(
      `UPDATE diagnostic_catalog_items SET ${sets.join(", ")}
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL
       RETURNING *`,
      params,
    );
    return row ? mapDiagnosticCatalog(row) : null;
  }

  async createDiagnosticOrder(
    order: DiagnosticOrderRecord,
    items: DiagnosticOrderItemRecord[],
  ): Promise<void> {
    await this.db.query(
      `INSERT INTO diagnostic_orders
         (id, organization_id, facility_id, patient_id, encounter_id,
          ordered_by_practitioner_id, ordered_by_user_id, status, priority,
          clinical_indication, version)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
      [
        order.id,
        order.organizationId,
        order.facilityId,
        order.patientId,
        order.encounterId,
        order.practitionerId,
        order.orderedByUserId,
        order.status,
        order.priority,
        order.clinicalIndication,
        order.version,
      ],
    );
    for (const item of items) {
      await this.db.query(
        `INSERT INTO diagnostic_order_items
           (id, organization_id, order_id, catalog_item_id, status,
            price_minor, currency, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
        [
          item.id,
          item.organizationId,
          item.orderId,
          item.catalogItemId,
          item.status,
          item.priceMinor,
          item.currency,
          item.version,
        ],
      );
    }
  }

  async findDiagnosticOrder(
    organizationId: string,
    orderId: string,
  ): Promise<DiagnosticOrderRecord | null> {
    const row = await this.one(
      `SELECT * FROM diagnostic_orders
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, orderId],
    );
    return row ? mapDiagnosticOrder(row) : null;
  }

  async listDiagnosticOrders(input: {
    organizationId: string;
    patientId?: string;
    encounterId?: string;
    facilityId?: string;
    status?: string;
  }): Promise<DiagnosticOrderRecord[]> {
    const rows = await this.many(
      `SELECT * FROM diagnostic_orders
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR patient_id = $2)
         AND ($3::uuid IS NULL OR encounter_id = $3)
         AND ($4::uuid IS NULL OR facility_id = $4)
         AND ($5::text IS NULL OR status::text = $5)
       ORDER BY created_at DESC
       LIMIT 500`,
      [
        input.organizationId,
        input.patientId ?? null,
        input.encounterId ?? null,
        input.facilityId ?? null,
        input.status ?? null,
      ],
    );
    return rows.map(mapDiagnosticOrder);
  }

  async updateDiagnosticOrder(
    organizationId: string,
    orderId: string,
    patch: Partial<DiagnosticOrderRecord>,
  ): Promise<DiagnosticOrderRecord | null> {
    const row = await this.patchRow(
      "diagnostic_orders",
      organizationId,
      orderId,
      patch as Record<string, unknown>,
      { status: "status", cancelReason: "cancel_reason" },
      "AND deleted_at IS NULL",
    );
    return row ? mapDiagnosticOrder(row) : null;
  }

  async listDiagnosticOrderItems(
    organizationId: string,
    orderId: string,
  ): Promise<DiagnosticOrderItemRecord[]> {
    const rows = await this.many(
      `SELECT * FROM diagnostic_order_items
       WHERE organization_id = $1 AND order_id = $2
       ORDER BY created_at`,
      [organizationId, orderId],
    );
    return rows.map(mapDiagnosticOrderItem);
  }

  async findDiagnosticOrderItem(
    organizationId: string,
    itemId: string,
  ): Promise<DiagnosticOrderItemRecord | null> {
    const row = await this.one(
      "SELECT * FROM diagnostic_order_items WHERE organization_id = $1 AND id = $2",
      [organizationId, itemId],
    );
    return row ? mapDiagnosticOrderItem(row) : null;
  }

  async updateDiagnosticOrderItem(
    organizationId: string,
    itemId: string,
    patch: Partial<DiagnosticOrderItemRecord>,
  ): Promise<DiagnosticOrderItemRecord | null> {
    const row = await this.patchRow(
      "diagnostic_order_items",
      organizationId,
      itemId,
      patch as Record<string, unknown>,
      {
        status: "status",
        specimenId: "specimen_id",
        collectedByUserId: "collected_by_user_id",
        collectedAt: "collected_at",
        processingAt: "processing_at",
        completedAt: "completed_at",
        cancelReason: "cancel_reason",
      },
    );
    return row ? mapDiagnosticOrderItem(row) : null;
  }

  async createDiagnosticResult(result: DiagnosticResultRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO diagnostic_results
         (id, organization_id, order_item_id, patient_id, status, result_status,
          result_value, numeric_value, result_unit, reference_range, flag,
          interpretation, entered_by_user_id, entered_at,
          authorized_by_user_id, authorized_at, supersedes_id,
          amendment_reason, result_version, version)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20)`,
      [
        result.id,
        result.organizationId,
        result.orderItemId,
        result.patientId,
        result.resultStatus === "authorized" ? "reviewed" : "completed",
        result.resultStatus,
        result.value,
        result.numericValue === null ? null : String(result.numericValue),
        result.unit,
        result.referenceRange,
        result.flag,
        result.interpretation,
        result.enteredByUserId,
        result.enteredAt?.toISOString() ?? null,
        result.authorizedByUserId,
        result.authorizedAt?.toISOString() ?? null,
        result.supersedesId,
        result.amendmentReason,
        result.resultVersion,
        result.version,
      ],
    );
  }

  async findDiagnosticResult(
    organizationId: string,
    resultId: string,
  ): Promise<DiagnosticResultRecord | null> {
    const row = await this.one(
      "SELECT * FROM diagnostic_results WHERE organization_id = $1 AND id = $2",
      [organizationId, resultId],
    );
    return row ? mapDiagnosticResult(row) : null;
  }

  async findCurrentResultForItem(
    organizationId: string,
    orderItemId: string,
  ): Promise<DiagnosticResultRecord | null> {
    const row = await this.one(
      `SELECT * FROM diagnostic_results
       WHERE organization_id = $1 AND order_item_id = $2
         AND result_status IN ('entered', 'authorized')
       ORDER BY result_version DESC
       LIMIT 1`,
      [organizationId, orderItemId],
    );
    return row ? mapDiagnosticResult(row) : null;
  }

  async listDiagnosticResults(
    organizationId: string,
    orderItemId: string,
  ): Promise<DiagnosticResultRecord[]> {
    const rows = await this.many(
      `SELECT * FROM diagnostic_results
       WHERE organization_id = $1 AND order_item_id = $2
       ORDER BY result_version`,
      [organizationId, orderItemId],
    );
    return rows.map(mapDiagnosticResult);
  }

  async updateDiagnosticResult(
    organizationId: string,
    resultId: string,
    patch: Partial<DiagnosticResultRecord>,
  ): Promise<DiagnosticResultRecord | null> {
    const row = await this.patchRow(
      "diagnostic_results",
      organizationId,
      resultId,
      patch as Record<string, unknown>,
      {
        resultStatus: "result_status",
        authorizedByUserId: "authorized_by_user_id",
        authorizedAt: "authorized_at",
      },
    );
    if (row && patch.resultStatus) {
      await this.db.query(
        `UPDATE diagnostic_results
         SET status = CASE WHEN $3 = 'authorized' THEN 'reviewed'::diagnostic_status
                           ELSE 'completed'::diagnostic_status END
         WHERE organization_id = $1 AND id = $2`,
        [organizationId, resultId, patch.resultStatus],
      );
    }
    return row ? mapDiagnosticResult(row) : null;
  }

  async createNotification(notification: NotificationRecord): Promise<boolean> {
    const row = await this.one(
      `INSERT INTO notifications
         (id, organization_id, facility_id, recipient_user_id,
          recipient_patient_id, channel, status, template_code, title, body,
          payload, scheduled_at, dedupe_key)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)
       ON CONFLICT (organization_id, dedupe_key)
         WHERE dedupe_key IS NOT NULL DO NOTHING
       RETURNING id`,
      [
        notification.id,
        notification.organizationId,
        notification.facilityId,
        notification.recipientUserId,
        notification.patientId,
        notification.channel,
        notification.status,
        notification.templateCode,
        notification.title,
        notification.body,
        JSON.stringify(notification.payload),
        notification.scheduledAt?.toISOString() ?? null,
        notification.dedupeKey,
      ],
    );
    return row !== null;
  }

  async listNotifications(
    organizationId: string,
    templateCode?: string,
  ): Promise<NotificationRecord[]> {
    const rows = await this.many(
      `SELECT * FROM notifications
       WHERE organization_id = $1
         AND ($2::text IS NULL OR template_code = $2)
       ORDER BY created_at`,
      [organizationId, templateCode ?? null],
    );
    return rows.map(mapNotification);
  }

  /* Billing, notifications, reports, audit (Phase 7) -------------- */

  /** Whitelisted patch for tables without a version column. */
  private async patchRowPlain(
    table: string,
    organizationId: string,
    id: string,
    patch: Record<string, unknown>,
    columns: Record<string, string>,
  ): Promise<Row | null> {
    const sets: string[] = [];
    const params: unknown[] = [organizationId, id];
    for (const [field, column] of Object.entries(columns)) {
      if (!(field in patch)) continue;
      const value = patch[field];
      params.push(
        value instanceof Date
          ? value.toISOString()
          : value !== null && typeof value === "object"
            ? JSON.stringify(value)
            : value,
      );
      sets.push(`${column} = $${params.length}`);
    }
    if (sets.length === 0) {
      return this.one(`SELECT * FROM ${table} WHERE organization_id = $1 AND id = $2`, params);
    }
    return this.one(
      `UPDATE ${table} SET ${sets.join(", ")}
       WHERE organization_id = $1 AND id = $2 RETURNING *`,
      params,
    );
  }

  async createServiceCatalogItem(item: ServiceCatalogRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO service_catalog_items
           (id, organization_id, facility_id, code, name, category,
            price_minor, currency, tax_rate_bps, diagnostic_catalog_item_id,
            status, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
        [
          item.id,
          item.organizationId,
          item.facilityId,
          item.code,
          item.name,
          item.category,
          item.priceMinor,
          item.currency,
          item.taxRateBps,
          item.diagnosticCatalogItemId,
          item.status,
          item.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("service code already exists");
      }
      throw error;
    }
  }

  async findServiceCatalogItem(
    organizationId: string,
    itemId: string,
  ): Promise<ServiceCatalogRecord | null> {
    const row = await this.one(
      `SELECT * FROM service_catalog_items
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, itemId],
    );
    return row ? mapServiceCatalog(row) : null;
  }

  async listServiceCatalogItems(input: {
    organizationId: string;
    facilityId?: string;
    category?: string;
    status?: string;
    query?: string;
  }): Promise<ServiceCatalogRecord[]> {
    const rows = await this.many(
      `SELECT * FROM service_catalog_items
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR facility_id IS NULL OR facility_id = $2)
         AND ($3::text IS NULL OR category = $3)
         AND ($4::text IS NULL OR status = $4)
         AND ($5::text IS NULL OR name ILIKE '%' || $5 || '%' OR code ILIKE '%' || $5 || '%')
       ORDER BY category, name`,
      [
        input.organizationId,
        input.facilityId ?? null,
        input.category ?? null,
        input.status ?? null,
        input.query ?? null,
      ],
    );
    return rows.map(mapServiceCatalog);
  }

  async updateServiceCatalogItem(
    organizationId: string,
    itemId: string,
    expectedVersion: number,
    patch: Partial<ServiceCatalogRecord>,
  ): Promise<ServiceCatalogRecord | null> {
    const row = await this.patchRow(
      "service_catalog_items",
      organizationId,
      itemId,
      patch as Record<string, unknown>,
      {
        name: "name",
        category: "category",
        priceMinor: "price_minor",
        currency: "currency",
        taxRateBps: "tax_rate_bps",
        diagnosticCatalogItemId: "diagnostic_catalog_item_id",
        status: "status",
      },
      "AND version = $3 AND deleted_at IS NULL",
      [expectedVersion],
    );
    return row ? mapServiceCatalog(row) : null;
  }

  async allocateInvoiceNumberValue(organizationId: string): Promise<number> {
    const row = await this.one(
      `INSERT INTO invoice_number_sequences (organization_id, next_value)
       VALUES ($1, 2)
       ON CONFLICT (organization_id) DO UPDATE
         SET next_value = invoice_number_sequences.next_value + 1,
             updated_at = now()
       RETURNING next_value - 1 AS allocated`,
      [organizationId],
    );
    return Number(row?.["allocated"]);
  }

  private async insertInvoiceItems(items: InvoiceItemRecord[]): Promise<void> {
    for (const item of items) {
      await this.db.query(
        `INSERT INTO invoice_items
           (id, organization_id, invoice_id, service_catalog_item_id,
            description, item_type, category, quantity, unit_price_minor,
            line_total_minor, discount_minor, tax_rate_bps, tax_minor,
            currency, source_type, source_id, sort_order)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)`,
        [
          item.id,
          item.organizationId,
          item.invoiceId,
          item.serviceCatalogItemId,
          item.description,
          item.category,
          item.category,
          item.quantity,
          item.unitPriceMinor,
          item.lineTotalMinor,
          item.discountMinor,
          item.taxRateBps,
          item.taxMinor,
          item.currency,
          item.sourceType,
          item.sourceId,
          item.sortOrder,
        ],
      );
    }
  }

  async createInvoice(invoice: InvoiceRecord, items: InvoiceItemRecord[]): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO invoices
           (id, organization_id, facility_id, patient_id, encounter_id,
            appointment_id, practitioner_id, invoice_number, status, currency,
            subtotal_minor, discount_minor, tax_minor, total_minor,
            adjustment_minor, paid_minor, issued_at, due_at,
            created_by_user_id, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20)`,
        [
          invoice.id,
          invoice.organizationId,
          invoice.facilityId,
          invoice.patientId,
          invoice.encounterId,
          invoice.appointmentId,
          invoice.practitionerId,
          invoice.invoiceNumber,
          invoice.status,
          invoice.currency,
          invoice.subtotalMinor,
          invoice.discountMinor,
          invoice.taxMinor,
          invoice.totalMinor,
          invoice.adjustmentMinor,
          invoice.paidMinor,
          invoice.issuedAt?.toISOString() ?? null,
          invoice.dueAt?.toISOString() ?? null,
          invoice.createdByUserId,
          invoice.version,
        ],
      );
      await this.insertInvoiceItems(items);
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("charge already billed");
      }
      throw error;
    }
  }

  async findInvoice(organizationId: string, invoiceId: string): Promise<InvoiceRecord | null> {
    const row = await this.one(
      `SELECT * FROM invoices
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, invoiceId],
    );
    return row ? mapInvoice(row) : null;
  }

  async listInvoices(input: {
    organizationId: string;
    facilityId?: string;
    patientId?: string;
    status?: string;
    page: number;
    pageSize: number;
  }): Promise<{ items: InvoiceRecord[]; total: number }> {
    const where = `organization_id = $1 AND deleted_at IS NULL
      AND ($2::uuid IS NULL OR facility_id = $2)
      AND ($3::uuid IS NULL OR patient_id = $3)
      AND ($4::text IS NULL OR status::text = $4)`;
    const params = [
      input.organizationId,
      input.facilityId ?? null,
      input.patientId ?? null,
      input.status ?? null,
    ];
    const count = await this.one(
      `SELECT count(*)::int AS total FROM invoices WHERE ${where}`,
      params,
    );
    const rows = await this.many(
      `SELECT * FROM invoices WHERE ${where}
       ORDER BY created_at DESC LIMIT $5 OFFSET $6`,
      [...params, input.pageSize, (input.page - 1) * input.pageSize],
    );
    return { items: rows.map(mapInvoice), total: Number(count?.["total"] ?? 0) };
  }

  async listInvoicesInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<InvoiceRecord[]> {
    const rows = await this.many(
      `SELECT * FROM invoices
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR facility_id = $2)
         AND created_at >= $3 AND created_at < $4
       ORDER BY created_at`,
      [
        input.organizationId,
        input.facilityId ?? null,
        input.fromUtc.toISOString(),
        input.toUtc.toISOString(),
      ],
    );
    return rows.map(mapInvoice);
  }

  async listInvoiceItems(organizationId: string, invoiceId: string): Promise<InvoiceItemRecord[]> {
    const rows = await this.many(
      `SELECT * FROM invoice_items
       WHERE organization_id = $1 AND invoice_id = $2
       ORDER BY sort_order, created_at`,
      [organizationId, invoiceId],
    );
    return rows.map(mapInvoiceItem);
  }

  private invoicePatchColumns(): Record<string, string> {
    return {
      invoiceNumber: "invoice_number",
      status: "status",
      currency: "currency",
      subtotalMinor: "subtotal_minor",
      discountMinor: "discount_minor",
      taxMinor: "tax_minor",
      totalMinor: "total_minor",
      adjustmentMinor: "adjustment_minor",
      paidMinor: "paid_minor",
      issuedAt: "issued_at",
      dueAt: "due_at",
      voidReason: "void_reason",
      voidedAt: "voided_at",
      voidedByUserId: "voided_by_user_id",
    };
  }

  async updateInvoiceDraft(
    organizationId: string,
    invoiceId: string,
    expectedVersion: number,
    patch: Partial<InvoiceRecord>,
    items: InvoiceItemRecord[] | null,
  ): Promise<InvoiceRecord | null> {
    try {
      const row = await this.patchRow(
        "invoices",
        organizationId,
        invoiceId,
        patch as Record<string, unknown>,
        this.invoicePatchColumns(),
        "AND version = $3 AND status = 'draft' AND deleted_at IS NULL",
        [expectedVersion],
      );
      if (!row) return null;
      if (items) {
        await this.db.query(
          `DELETE FROM invoice_items WHERE organization_id = $1 AND invoice_id = $2`,
          [organizationId, invoiceId],
        );
        await this.insertInvoiceItems(items);
      }
      return mapInvoice(row);
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("charge already billed");
      }
      throw error;
    }
  }

  async updateInvoice(
    organizationId: string,
    invoiceId: string,
    patch: Partial<InvoiceRecord>,
  ): Promise<InvoiceRecord | null> {
    const row = await this.patchRow(
      "invoices",
      organizationId,
      invoiceId,
      patch as Record<string, unknown>,
      this.invoicePatchColumns(),
      "AND deleted_at IS NULL",
    );
    return row ? mapInvoice(row) : null;
  }

  async clearInvoiceItemSources(organizationId: string, invoiceId: string): Promise<void> {
    await this.db.query(
      `UPDATE invoice_items SET source_type = NULL, source_id = NULL, updated_at = now()
       WHERE organization_id = $1 AND invoice_id = $2`,
      [organizationId, invoiceId],
    );
  }

  async findInvoiceItemBySource(
    organizationId: string,
    sourceType: string,
    sourceId: string,
  ): Promise<InvoiceItemRecord | null> {
    const row = await this.one(
      `SELECT * FROM invoice_items
       WHERE organization_id = $1 AND source_type = $2 AND source_id = $3`,
      [organizationId, sourceType, sourceId],
    );
    return row ? mapInvoiceItem(row) : null;
  }

  async createInvoiceAdjustment(adjustment: InvoiceAdjustmentRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO invoice_adjustments
         (id, organization_id, invoice_id, kind, amount_minor, currency,
          reason, created_by_user_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [
        adjustment.id,
        adjustment.organizationId,
        adjustment.invoiceId,
        adjustment.kind,
        adjustment.amountMinor,
        adjustment.currency,
        adjustment.reason,
        adjustment.createdByUserId,
      ],
    );
  }

  async listInvoiceAdjustments(
    organizationId: string,
    invoiceId: string,
  ): Promise<InvoiceAdjustmentRecord[]> {
    const rows = await this.many(
      `SELECT * FROM invoice_adjustments
       WHERE organization_id = $1 AND invoice_id = $2 ORDER BY created_at`,
      [organizationId, invoiceId],
    );
    return rows.map(mapInvoiceAdjustment);
  }

  async createPayment(payment: PaymentRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO payments
           (id, organization_id, facility_id, invoice_id, patient_id, method,
            amount_minor, currency, reference, idempotency_key,
            received_by_user_id, received_at, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,1)`,
        [
          payment.id,
          payment.organizationId,
          payment.facilityId,
          payment.invoiceId,
          payment.patientId,
          payment.method,
          payment.amountMinor,
          payment.currency,
          payment.reference,
          payment.idempotencyKey,
          payment.receivedByUserId,
          payment.receivedAt.toISOString(),
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("payment already recorded");
      }
      throw error;
    }
  }

  async findPaymentByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<PaymentRecord | null> {
    const row = await this.one(
      `SELECT * FROM payments WHERE organization_id = $1 AND idempotency_key = $2`,
      [organizationId, idempotencyKey],
    );
    return row ? mapPayment(row) : null;
  }

  async listPayments(organizationId: string, invoiceId: string): Promise<PaymentRecord[]> {
    const rows = await this.many(
      `SELECT * FROM payments
       WHERE organization_id = $1 AND invoice_id = $2 ORDER BY received_at, created_at`,
      [organizationId, invoiceId],
    );
    return rows.map(mapPayment);
  }

  async listPaymentsInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<PaymentRecord[]> {
    const rows = await this.many(
      `SELECT * FROM payments
       WHERE organization_id = $1
         AND ($2::uuid IS NULL OR facility_id = $2)
         AND received_at >= $3 AND received_at < $4
       ORDER BY received_at`,
      [
        input.organizationId,
        input.facilityId ?? null,
        input.fromUtc.toISOString(),
        input.toUtc.toISOString(),
      ],
    );
    return rows.map(mapPayment);
  }

  async createRefund(refund: RefundRecord): Promise<void> {
    try {
      await this.db.query(
        `INSERT INTO refunds
           (id, organization_id, facility_id, payment_id, invoice_id,
            amount_minor, currency, reason, status, method, return_reference,
            requested_by_user_id, requested_at, idempotency_key, version)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)`,
        [
          refund.id,
          refund.organizationId,
          refund.facilityId,
          refund.paymentId,
          refund.invoiceId,
          refund.amountMinor,
          refund.currency,
          refund.reason,
          refund.status,
          refund.method,
          refund.returnReference,
          refund.requestedByUserId,
          refund.requestedAt.toISOString(),
          refund.idempotencyKey,
          refund.version,
        ],
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new ClinicStoreConflict("refund already requested");
      }
      throw error;
    }
  }

  async findRefund(organizationId: string, refundId: string): Promise<RefundRecord | null> {
    const row = await this.one(`SELECT * FROM refunds WHERE organization_id = $1 AND id = $2`, [
      organizationId,
      refundId,
    ]);
    return row ? mapRefund(row) : null;
  }

  async findRefundByIdempotencyKey(
    organizationId: string,
    idempotencyKey: string,
  ): Promise<RefundRecord | null> {
    const row = await this.one(
      `SELECT * FROM refunds WHERE organization_id = $1 AND idempotency_key = $2`,
      [organizationId, idempotencyKey],
    );
    return row ? mapRefund(row) : null;
  }

  async listRefunds(organizationId: string, invoiceId: string): Promise<RefundRecord[]> {
    const rows = await this.many(
      `SELECT * FROM refunds
       WHERE organization_id = $1 AND invoice_id = $2 ORDER BY requested_at, created_at`,
      [organizationId, invoiceId],
    );
    return rows.map(mapRefund);
  }

  async listRefundsInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromUtc: Date;
    toUtc: Date;
  }): Promise<RefundRecord[]> {
    const rows = await this.many(
      `SELECT * FROM refunds
       WHERE organization_id = $1
         AND ($2::uuid IS NULL OR facility_id = $2)
         AND COALESCE(refunded_at, created_at) >= $3
         AND COALESCE(refunded_at, created_at) < $4
       ORDER BY created_at`,
      [
        input.organizationId,
        input.facilityId ?? null,
        input.fromUtc.toISOString(),
        input.toUtc.toISOString(),
      ],
    );
    return rows.map(mapRefund);
  }

  async updateRefund(
    organizationId: string,
    refundId: string,
    patch: Partial<RefundRecord>,
  ): Promise<RefundRecord | null> {
    const row = await this.patchRow(
      "refunds",
      organizationId,
      refundId,
      patch as Record<string, unknown>,
      {
        status: "status",
        method: "method",
        returnReference: "return_reference",
        approvedByUserId: "approved_by_user_id",
        decidedAt: "decided_at",
        decisionNote: "decision_note",
        refundedAt: "refunded_at",
      },
    );
    return row ? mapRefund(row) : null;
  }

  async createNotificationFull(notification: NotificationFullRecord): Promise<boolean> {
    const row = await this.one(
      `INSERT INTO notifications
         (id, organization_id, facility_id, recipient_user_id,
          recipient_patient_id, appointment_id, channel, status, template_code,
          title, body, payload, scheduled_at, dedupe_key, attempt_count,
          max_attempts, recipient_address, critical)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)
       ON CONFLICT (organization_id, dedupe_key)
         WHERE dedupe_key IS NOT NULL DO NOTHING
       RETURNING id`,
      [
        notification.id,
        notification.organizationId,
        notification.facilityId,
        notification.recipientUserId,
        notification.patientId,
        notification.appointmentId,
        notification.channel,
        notification.status,
        notification.templateCode,
        notification.title,
        notification.body,
        JSON.stringify(notification.payload),
        notification.scheduledAt?.toISOString() ?? null,
        notification.dedupeKey,
        notification.attemptCount,
        notification.maxAttempts,
        notification.recipientAddress,
        notification.critical,
      ],
    );
    return row !== null;
  }

  async findNotification(
    organizationId: string,
    notificationId: string,
  ): Promise<NotificationFullRecord | null> {
    const row = await this.one(
      `SELECT * FROM notifications WHERE organization_id = $1 AND id = $2`,
      [organizationId, notificationId],
    );
    return row ? mapNotificationFull(row) : null;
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
    const where = `organization_id = $1
      AND ($2::uuid IS NULL OR facility_id = $2)
      AND ($3::uuid IS NULL OR recipient_patient_id = $3)
      AND ($4::text IS NULL OR channel::text = $4)
      AND ($5::text IS NULL OR status::text = $5)
      AND ($6::text IS NULL OR template_code = $6)`;
    const params = [
      input.organizationId,
      input.facilityId ?? null,
      input.patientId ?? null,
      input.channel ?? null,
      input.status ?? null,
      input.templateCode ?? null,
    ];
    const count = await this.one(
      `SELECT count(*)::int AS total FROM notifications WHERE ${where}`,
      params,
    );
    const rows = await this.many(
      `SELECT * FROM notifications WHERE ${where}
       ORDER BY created_at DESC LIMIT $7 OFFSET $8`,
      [...params, input.pageSize, (input.page - 1) * input.pageSize],
    );
    return { items: rows.map(mapNotificationFull), total: Number(count?.["total"] ?? 0) };
  }

  async listDueNotifications(
    organizationId: string,
    asOf: Date,
    limit: number,
  ): Promise<NotificationFullRecord[]> {
    const rows = await this.many(
      `SELECT * FROM notifications
       WHERE organization_id = $1
         AND ((status IN ('scheduled', 'pending')
               AND (scheduled_at IS NULL OR scheduled_at <= $2))
              OR (status = 'failed' AND next_attempt_at IS NOT NULL
                  AND next_attempt_at <= $2))
       ORDER BY scheduled_at NULLS FIRST, created_at
       LIMIT $3`,
      [organizationId, asOf.toISOString(), limit],
    );
    return rows.map(mapNotificationFull);
  }

  async updateNotification(
    organizationId: string,
    notificationId: string,
    patch: Partial<NotificationFullRecord>,
  ): Promise<NotificationFullRecord | null> {
    const row = await this.patchRowPlain(
      "notifications",
      organizationId,
      notificationId,
      { ...patch, updatedAt: new Date() } as Record<string, unknown>,
      {
        status: "status",
        scheduledAt: "scheduled_at",
        attemptCount: "attempt_count",
        maxAttempts: "max_attempts",
        nextAttemptAt: "next_attempt_at",
        lastAttemptAt: "last_attempt_at",
        deliveredAt: "delivered_at",
        failureReason: "failure_reason",
        recipientAddress: "recipient_address",
        critical: "critical",
        sentAt: "sent_at",
        readAt: "read_at",
        readByUserId: "read_by_user_id",
        updatedAt: "updated_at",
      },
    );
    return row ? mapNotificationFull(row) : null;
  }

  async createNotificationAttempt(attempt: NotificationAttemptRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO notification_attempts
         (id, organization_id, notification_id, attempt_number, status,
          provider, error, attempted_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [
        attempt.id,
        attempt.organizationId,
        attempt.notificationId,
        attempt.attemptNumber,
        attempt.status,
        attempt.provider,
        attempt.error,
        attempt.attemptedAt.toISOString(),
      ],
    );
  }

  async listNotificationAttempts(
    organizationId: string,
    notificationId: string,
  ): Promise<NotificationAttemptRecord[]> {
    const rows = await this.many(
      `SELECT * FROM notification_attempts
       WHERE organization_id = $1 AND notification_id = $2
       ORDER BY attempt_number`,
      [organizationId, notificationId],
    );
    return rows.map(mapNotificationAttempt);
  }

  async upsertNotificationPreference(
    preference: NotificationPreferenceRecord,
  ): Promise<NotificationPreferenceRecord> {
    const row = await this.one(
      `INSERT INTO patient_notification_preferences
         (id, organization_id, patient_id, channel, opted_out, updated_by_user_id)
       VALUES ($1,$2,$3,$4,$5,$6)
       ON CONFLICT (organization_id, patient_id, channel) DO UPDATE
         SET opted_out = EXCLUDED.opted_out,
             updated_by_user_id = EXCLUDED.updated_by_user_id,
             updated_at = now()
       RETURNING *`,
      [
        preference.id,
        preference.organizationId,
        preference.patientId,
        preference.channel,
        preference.optedOut,
        preference.updatedByUserId,
      ],
    );
    return mapNotificationPreference(row as Row);
  }

  async listNotificationPreferences(
    organizationId: string,
    patientId: string,
  ): Promise<NotificationPreferenceRecord[]> {
    const rows = await this.many(
      `SELECT * FROM patient_notification_preferences
       WHERE organization_id = $1 AND patient_id = $2 ORDER BY channel`,
      [organizationId, patientId],
    );
    return rows.map(mapNotificationPreference);
  }

  async listQueueEntriesInRange(input: {
    organizationId: string;
    facilityId?: string;
    fromDate: string;
    toDate: string;
  }): Promise<QueueEntryRecord[]> {
    const rows = await this.many(
      `SELECT * FROM queue_entries
       WHERE organization_id = $1
         AND ($2::uuid IS NULL OR facility_id = $2)
         AND service_date >= $3::date AND service_date <= $4::date
       ORDER BY service_date, token_number`,
      [input.organizationId, input.facilityId ?? null, input.fromDate, input.toDate],
    );
    return rows.map(mapQueueEntry);
  }

  async createReportExportJob(job: ReportExportJobRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO report_export_jobs
         (id, organization_id, facility_id, requested_by_user_id, report_type,
          format, params, status)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [
        job.id,
        job.organizationId,
        job.facilityId,
        job.requestedByUserId,
        job.reportType,
        job.format,
        JSON.stringify(job.params),
        job.status,
      ],
    );
  }

  async findReportExportJob(
    organizationId: string,
    jobId: string,
  ): Promise<ReportExportJobRecord | null> {
    const row = await this.one(
      `SELECT * FROM report_export_jobs WHERE organization_id = $1 AND id = $2`,
      [organizationId, jobId],
    );
    return row ? mapReportExportJob(row) : null;
  }

  async listReportExportJobs(organizationId: string): Promise<ReportExportJobRecord[]> {
    const rows = await this.many(
      `SELECT * FROM report_export_jobs
       WHERE organization_id = $1 ORDER BY created_at DESC LIMIT 100`,
      [organizationId],
    );
    return rows.map(mapReportExportJob);
  }

  async updateReportExportJob(
    organizationId: string,
    jobId: string,
    patch: Partial<ReportExportJobRecord>,
  ): Promise<ReportExportJobRecord | null> {
    const row = await this.patchRowPlain(
      "report_export_jobs",
      organizationId,
      jobId,
      patch as Record<string, unknown>,
      {
        status: "status",
        resultContent: "result_content",
        resultSizeBytes: "result_size_bytes",
        rowCount: "row_count",
        error: "error",
        startedAt: "started_at",
        completedAt: "completed_at",
      },
    );
    return row ? mapReportExportJob(row) : null;
  }

  async createDataExportRequest(request: DataExportRequestRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO data_export_requests
         (id, organization_id, patient_id, scope, status, reason,
          requested_by_user_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7)`,
      [
        request.id,
        request.organizationId,
        request.patientId,
        request.scope,
        request.status,
        request.reason,
        request.requestedByUserId,
      ],
    );
  }

  async findDataExportRequest(
    organizationId: string,
    requestId: string,
  ): Promise<DataExportRequestRecord | null> {
    const row = await this.one(
      `SELECT * FROM data_export_requests WHERE organization_id = $1 AND id = $2`,
      [organizationId, requestId],
    );
    return row ? mapDataExportRequest(row) : null;
  }

  async listDataExportRequests(organizationId: string): Promise<DataExportRequestRecord[]> {
    const rows = await this.many(
      `SELECT * FROM data_export_requests
       WHERE organization_id = $1 ORDER BY created_at DESC LIMIT 100`,
      [organizationId],
    );
    return rows.map(mapDataExportRequest);
  }

  async updateDataExportRequest(
    organizationId: string,
    requestId: string,
    patch: Partial<DataExportRequestRecord>,
  ): Promise<DataExportRequestRecord | null> {
    const row = await this.patchRowPlain(
      "data_export_requests",
      organizationId,
      requestId,
      { ...patch, updatedAt: new Date() } as Record<string, unknown>,
      {
        status: "status",
        decidedByUserId: "decided_by_user_id",
        decidedAt: "decided_at",
        decisionNote: "decision_note",
        bundle: "bundle",
        updatedAt: "updated_at",
      },
    );
    return row ? mapDataExportRequest(row) : null;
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
    const where = `organization_id = $1
      AND ($2::uuid IS NULL OR actor_user_id = $2)
      AND ($3::text IS NULL OR action ILIKE '%' || $3 || '%')
      AND ($4::text IS NULL OR entity_type = $4)
      AND ($5::uuid IS NULL OR entity_id = $5)
      AND ($6::uuid IS NULL OR facility_id = $6)
      AND ($7::timestamptz IS NULL OR created_at >= $7)
      AND ($8::timestamptz IS NULL OR created_at < $8)`;
    const params = [
      input.organizationId,
      input.actorUserId ?? null,
      input.action ?? null,
      input.entityType ?? null,
      input.entityId ?? null,
      input.facilityId ?? null,
      input.fromUtc?.toISOString() ?? null,
      input.toUtc?.toISOString() ?? null,
    ];
    const count = await this.one(
      `SELECT count(*)::int AS total FROM audit_logs WHERE ${where}`,
      params,
    );
    const rows = await this.many(
      `SELECT * FROM audit_logs WHERE ${where}
       ORDER BY created_at DESC LIMIT $9 OFFSET $10`,
      [...params, input.pageSize, (input.page - 1) * input.pageSize],
    );
    return { items: rows.map(mapAuditLog), total: Number(count?.["total"] ?? 0) };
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
