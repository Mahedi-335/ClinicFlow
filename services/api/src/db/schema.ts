/**
 * ClinicFlow database schema (Drizzle ORM, PostgreSQL).
 *
 * Tenant rules enforced here and in the SQL migration:
 * - Every tenant-owned table carries organization_id; facility-scoped
 *   tables also carry facility_id.
 * - Composite foreign keys (organization_id, parent_id) reference
 *   (organization_id, id) on the parent, so a row can never point at
 *   another organization's record, even if application code is wrong.
 * - Row-Level Security (migration 0002) is the second wall: the app
 *   role only sees rows for the organization set transactionally by
 *   the tenant-context helper.
 * - Money is integer minor units plus a currency code, never float.
 * - Clinical and financial records carry an optimistic-lock version.
 */
import {
  bigint,
  boolean,
  char,
  date,
  foreignKey,
  index,
  integer,
  jsonb,
  pgEnum,
  pgTable,
  text,
  time,
  timestamp,
  unique,
  uuid,
} from "drizzle-orm/pg-core";

const id = () => uuid("id").primaryKey().defaultRandom();
const organizationId = () => uuid("organization_id").notNull();
const facilityId = () => uuid("facility_id").notNull();
const createdAt = () => timestamp("created_at", { withTimezone: true }).notNull().defaultNow();
const updatedAt = () => timestamp("updated_at", { withTimezone: true }).notNull().defaultNow();
const deletedAt = () => timestamp("deleted_at", { withTimezone: true });
const version = () => integer("version").notNull().default(1);
const moneyMinor = (name: string) => bigint(name, { mode: "number" }).notNull();
const currency = () => char("currency", { length: 3 }).notNull();

export const facilityTypeEnum = pgEnum("facility_type", [
  "single_doctor_chamber",
  "multi_doctor_clinic",
  "general_practice",
  "specialty_clinic",
  "polyclinic",
  "diagnostic_center",
  "outpatient_center",
  "multi_branch_network",
]);
export const membershipStatusEnum = pgEnum("membership_status", [
  "invited",
  "active",
  "suspended",
  "revoked",
]);
export const appointmentStatusEnum = pgEnum("appointment_status", [
  "requested",
  "confirmed",
  "checked_in",
  "in_progress",
  "completed",
  "cancelled",
  "no_show",
]);
export const queueStatusEnum = pgEnum("queue_status", ["open", "paused", "closed"]);
export const queueEntryStatusEnum = pgEnum("queue_entry_status", [
  "waiting",
  "called",
  "serving",
  "skipped",
  "completed",
  "cancelled",
]);
export const encounterStatusEnum = pgEnum("encounter_status", [
  "draft",
  "in_progress",
  "finalized",
  "amended",
  "cancelled",
  "completed",
]);
export const clinicalNoteStatusEnum = pgEnum("clinical_note_status", [
  "draft",
  "final",
  "amended",
  "superseded",
]);
export const prescriptionStatusEnum = pgEnum("prescription_status", [
  "draft",
  "signed",
  "amended",
  "cancelled",
]);
export const diagnosticStatusEnum = pgEnum("diagnostic_status", [
  "ordered",
  "collected",
  "processing",
  "completed",
  "reviewed",
  "cancelled",
]);
export const invoiceStatusEnum = pgEnum("invoice_status", [
  "draft",
  "issued",
  "partially_paid",
  "paid",
  "void",
  "refunded",
]);
export const paymentMethodEnum = pgEnum("payment_method", [
  "cash",
  "card",
  "mobile_banking",
  "bank_transfer",
  "other",
  "other_local",
]);
export const notificationChannelEnum = pgEnum("notification_channel", [
  "in_app",
  "sms",
  "email",
  "push",
]);
export const notificationStatusEnum = pgEnum("notification_status", [
  "pending",
  "sent",
  "failed",
  "read",
  "scheduled",
  "cancelled",
  "delivered",
  "suppressed",
]);

/* ------------------------------------------------------------------ */
/* Organizations, facilities, departments, rooms                       */
/* ------------------------------------------------------------------ */

export const organizations = pgTable("organizations", {
  id: id(),
  name: text("name").notNull(),
  slug: text("slug").notNull().unique(),
  timezone: text("timezone").notNull().default("Asia/Dhaka"),
  defaultCurrency: char("default_currency", { length: 3 }).notNull().default("BDT"),
  defaultLocale: text("default_locale").notNull().default("en"),
  status: text("status").notNull().default("active"),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
  deletedAt: deletedAt(),
});

export const facilities = pgTable(
  "facilities",
  {
    id: id(),
    organizationId: organizationId(),
    name: text("name").notNull(),
    code: text("code").notNull(),
    type: facilityTypeEnum("type").notNull(),
    addressLine: text("address_line"),
    city: text("city"),
    countryCode: char("country_code", { length: 2 }).notNull().default("BD"),
    phone: text("phone"),
    timezone: text("timezone").notNull().default("Asia/Dhaka"),
    status: text("status").notNull().default("active"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("facilities_org_id_unique").on(t.organizationId, t.id),
    unique("facilities_org_code_unique").on(t.organizationId, t.code),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "facilities_organization_fk",
    }),
  ],
);

export const departments = pgTable(
  "departments",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    name: text("name").notNull(),
    code: text("code").notNull(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("departments_org_id_unique").on(t.organizationId, t.id),
    unique("departments_facility_code_unique").on(t.facilityId, t.code),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "departments_facility_fk",
    }),
  ],
);

export const rooms = pgTable(
  "rooms",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    departmentId: uuid("department_id"),
    name: text("name").notNull(),
    code: text("code").notNull(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("rooms_org_id_unique").on(t.organizationId, t.id),
    unique("rooms_facility_code_unique").on(t.facilityId, t.code),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "rooms_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.departmentId],
      foreignColumns: [departments.organizationId, departments.id],
      name: "rooms_department_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Users, memberships, roles, permissions                              */
/* users/permissions are global catalogs; access is granted only       */
/* through organization memberships, which are tenant-owned.           */
/* ------------------------------------------------------------------ */

export const users = pgTable("users", {
  id: id(),
  email: text("email").notNull(),
  passwordHash: text("password_hash"),
  displayName: text("display_name").notNull(),
  phone: text("phone"),
  mfaEnabled: boolean("mfa_enabled").notNull().default(false),
  status: text("status").notNull().default("active"),
  lastLoginAt: timestamp("last_login_at", { withTimezone: true }),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
  deletedAt: deletedAt(),
});

export const organizationMemberships = pgTable(
  "organization_memberships",
  {
    id: id(),
    organizationId: organizationId(),
    userId: uuid("user_id").notNull(),
    status: membershipStatusEnum("status").notNull().default("invited"),
    joinedAt: timestamp("joined_at", { withTimezone: true }),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("memberships_org_id_unique").on(t.organizationId, t.id),
    unique("memberships_org_user_unique").on(t.organizationId, t.userId),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "memberships_organization_fk",
    }),
    foreignKey({
      columns: [t.userId],
      foreignColumns: [users.id],
      name: "memberships_user_fk",
    }),
  ],
);

/** organization_id NULL = system role seeded for every clinic. */
export const roles = pgTable(
  "roles",
  {
    id: id(),
    organizationId: uuid("organization_id"),
    code: text("code").notNull(),
    name: text("name").notNull(),
    isSystem: boolean("is_system").notNull().default(false),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    index("roles_organization_idx").on(t.organizationId),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "roles_organization_fk",
    }),
  ],
);

export const permissions = pgTable("permissions", {
  id: id(),
  code: text("code").notNull().unique(),
  description: text("description").notNull().default(""),
  createdAt: createdAt(),
});

export const rolePermissions = pgTable(
  "role_permissions",
  {
    id: id(),
    organizationId: uuid("organization_id"),
    roleId: uuid("role_id").notNull(),
    permissionId: uuid("permission_id").notNull(),
    createdAt: createdAt(),
  },
  (t) => [
    unique("role_permissions_unique").on(t.roleId, t.permissionId),
    foreignKey({
      columns: [t.roleId],
      foreignColumns: [roles.id],
      name: "role_permissions_role_fk",
    }),
    foreignKey({
      columns: [t.permissionId],
      foreignColumns: [permissions.id],
      name: "role_permissions_permission_fk",
    }),
  ],
);

export const membershipRoles = pgTable(
  "membership_roles",
  {
    id: id(),
    organizationId: organizationId(),
    membershipId: uuid("membership_id").notNull(),
    roleId: uuid("role_id").notNull(),
    /** NULL = role applies across the whole organization. */
    facilityId: uuid("facility_id"),
    createdAt: createdAt(),
  },
  (t) => [
    index("membership_roles_membership_idx").on(t.membershipId),
    foreignKey({
      columns: [t.organizationId, t.membershipId],
      foreignColumns: [organizationMemberships.organizationId, organizationMemberships.id],
      name: "membership_roles_membership_fk",
    }),
    foreignKey({
      columns: [t.roleId],
      foreignColumns: [roles.id],
      name: "membership_roles_role_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "membership_roles_facility_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Patients                                                            */
/* ------------------------------------------------------------------ */

export const patients = pgTable(
  "patients",
  {
    id: id(),
    organizationId: organizationId(),
    patientNumber: text("patient_number").notNull(),
    fullName: text("full_name").notNull(),
    dateOfBirth: date("date_of_birth"),
    sex: text("sex"),
    bloodGroup: text("blood_group"),
    phone: text("phone"),
    email: text("email"),
    addressLine: text("address_line"),
    city: text("city"),
    emergencyContactName: text("emergency_contact_name"),
    emergencyContactPhone: text("emergency_contact_phone"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("patients_org_id_unique").on(t.organizationId, t.id),
    unique("patients_org_number_unique").on(t.organizationId, t.patientNumber),
    index("patients_org_name_idx").on(t.organizationId, t.fullName),
    index("patients_org_phone_idx").on(t.organizationId, t.phone),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "patients_organization_fk",
    }),
  ],
);

export const patientContacts = pgTable(
  "patient_contacts",
  {
    id: id(),
    organizationId: organizationId(),
    patientId: uuid("patient_id").notNull(),
    contactType: text("contact_type").notNull(),
    value: text("value").notNull(),
    isPrimary: boolean("is_primary").notNull().default(false),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "patient_contacts_patient_fk",
    }),
  ],
);

export const patientIdentifiers = pgTable(
  "patient_identifiers",
  {
    id: id(),
    organizationId: organizationId(),
    patientId: uuid("patient_id").notNull(),
    identifierType: text("identifier_type").notNull(),
    identifierValue: text("identifier_value").notNull(),
    issuingAuthority: text("issuing_authority"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("patient_identifiers_org_type_value_unique").on(
      t.organizationId,
      t.identifierType,
      t.identifierValue,
    ),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "patient_identifiers_patient_fk",
    }),
  ],
);

export const patientAllergies = pgTable(
  "patient_allergies",
  {
    id: id(),
    organizationId: organizationId(),
    patientId: uuid("patient_id").notNull(),
    substance: text("substance").notNull(),
    reaction: text("reaction"),
    severity: text("severity"),
    recordedByUserId: uuid("recorded_by_user_id"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "patient_allergies_patient_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Practitioners and availability                                      */
/* ------------------------------------------------------------------ */

export const practitioners = pgTable(
  "practitioners",
  {
    id: id(),
    organizationId: organizationId(),
    userId: uuid("user_id"),
    fullName: text("full_name").notNull(),
    title: text("title"),
    specialty: text("specialty"),
    registrationNumber: text("registration_number"),
    phone: text("phone"),
    email: text("email"),
    consultationFeeMinor: bigint("consultation_fee_minor", { mode: "number" }),
    consultationFeeCurrency: char("consultation_fee_currency", { length: 3 }),
    status: text("status").notNull().default("active"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("practitioners_org_id_unique").on(t.organizationId, t.id),
    unique("practitioners_org_registration_unique").on(t.organizationId, t.registrationNumber),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "practitioners_organization_fk",
    }),
    foreignKey({
      columns: [t.userId],
      foreignColumns: [users.id],
      name: "practitioners_user_fk",
    }),
  ],
);

export const practitionerFacilities = pgTable(
  "practitioner_facilities",
  {
    id: id(),
    organizationId: organizationId(),
    practitionerId: uuid("practitioner_id").notNull(),
    facilityId: facilityId(),
    departmentId: uuid("department_id"),
    roomId: uuid("room_id"),
    isPrimary: boolean("is_primary").notNull().default(false),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("practitioner_facilities_unique").on(t.practitionerId, t.facilityId),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "practitioner_facilities_practitioner_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "practitioner_facilities_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.departmentId],
      foreignColumns: [departments.organizationId, departments.id],
      name: "practitioner_facilities_department_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.roomId],
      foreignColumns: [rooms.organizationId, rooms.id],
      name: "practitioner_facilities_room_fk",
    }),
  ],
);

export const practitionerAvailability = pgTable(
  "practitioner_availability",
  {
    id: id(),
    organizationId: organizationId(),
    practitionerId: uuid("practitioner_id").notNull(),
    facilityId: facilityId(),
    /** 0 = Sunday .. 6 = Saturday, in the facility timezone. */
    dayOfWeek: integer("day_of_week").notNull(),
    startsAt: time("starts_at").notNull(),
    endsAt: time("ends_at").notNull(),
    slotMinutes: integer("slot_minutes").notNull().default(15),
    maxPatients: integer("max_patients"),
    effectiveFrom: date("effective_from"),
    effectiveTo: date("effective_to"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    index("practitioner_availability_lookup_idx").on(
      t.organizationId,
      t.practitionerId,
      t.dayOfWeek,
    ),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "practitioner_availability_practitioner_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "practitioner_availability_facility_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Appointments and queue                                              */
/* ------------------------------------------------------------------ */

export const appointments = pgTable(
  "appointments",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    patientId: uuid("patient_id").notNull(),
    practitionerId: uuid("practitioner_id").notNull(),
    departmentId: uuid("department_id"),
    roomId: uuid("room_id"),
    status: appointmentStatusEnum("status").notNull().default("requested"),
    startsAt: timestamp("starts_at", { withTimezone: true }).notNull(),
    endsAt: timestamp("ends_at", { withTimezone: true }).notNull(),
    reason: text("reason"),
    reasonCategory: text("reason_category").notNull().default("consultation"),
    /** Restricted clinical detail: only encounters.read receives it. */
    reasonDetail: text("reason_detail"),
    priority: integer("priority").notNull().default(0),
    idempotencyKey: text("idempotency_key"),
    source: text("source").notNull().default("reception"),
    createdByUserId: uuid("created_by_user_id"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("appointments_org_id_unique").on(t.organizationId, t.id),
    index("appointments_facility_starts_idx").on(t.facilityId, t.startsAt),
    index("appointments_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "appointments_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "appointments_patient_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "appointments_practitioner_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.departmentId],
      foreignColumns: [departments.organizationId, departments.id],
      name: "appointments_department_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.roomId],
      foreignColumns: [rooms.organizationId, rooms.id],
      name: "appointments_room_fk",
    }),
  ],
);

export const appointmentStatusHistory = pgTable(
  "appointment_status_history",
  {
    id: id(),
    organizationId: organizationId(),
    appointmentId: uuid("appointment_id").notNull(),
    fromStatus: appointmentStatusEnum("from_status"),
    toStatus: appointmentStatusEnum("to_status").notNull(),
    changedByUserId: uuid("changed_by_user_id"),
    note: text("note"),
    metadata: jsonb("metadata"),
    createdAt: createdAt(),
  },
  (t) => [
    index("appointment_status_history_appointment_idx").on(t.appointmentId),
    foreignKey({
      columns: [t.organizationId, t.appointmentId],
      foreignColumns: [appointments.organizationId, appointments.id],
      name: "appointment_status_history_appointment_fk",
    }),
  ],
);

export const queues = pgTable(
  "queues",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    practitionerId: uuid("practitioner_id"),
    departmentId: uuid("department_id"),
    roomId: uuid("room_id"),
    serviceDate: date("service_date").notNull(),
    status: queueStatusEnum("status").notNull().default("open"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("queues_org_id_unique").on(t.organizationId, t.id),
    index("queues_facility_date_idx").on(t.facilityId, t.serviceDate),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "queues_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "queues_practitioner_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.departmentId],
      foreignColumns: [departments.organizationId, departments.id],
      name: "queues_department_fk",
    }),
  ],
);

export const queueEntries = pgTable(
  "queue_entries",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    queueId: uuid("queue_id").notNull(),
    patientId: uuid("patient_id").notNull(),
    appointmentId: uuid("appointment_id"),
    tokenNumber: integer("token_number").notNull(),
    serviceDate: date("service_date").notNull(),
    status: queueEntryStatusEnum("status").notNull().default("waiting"),
    priority: integer("priority").notNull().default(0),
    checkedInAt: timestamp("checked_in_at", { withTimezone: true }).notNull().defaultNow(),
    calledAt: timestamp("called_at", { withTimezone: true }),
    recallCount: integer("recall_count").notNull().default(0),
    servingAt: timestamp("serving_at", { withTimezone: true }),
    skippedAt: timestamp("skipped_at", { withTimezone: true }),
    completedAt: timestamp("completed_at", { withTimezone: true }),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("queue_entries_org_id_unique").on(t.organizationId, t.id),
    unique("queue_entries_token_unique").on(t.facilityId, t.serviceDate, t.queueId, t.tokenNumber),
    index("queue_entries_queue_status_idx").on(t.queueId, t.status),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "queue_entries_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.queueId],
      foreignColumns: [queues.organizationId, queues.id],
      name: "queue_entries_queue_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "queue_entries_patient_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.appointmentId],
      foreignColumns: [appointments.organizationId, appointments.id],
      name: "queue_entries_appointment_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Encounters, observations, clinical notes                            */
/* ------------------------------------------------------------------ */

export const encounters = pgTable(
  "encounters",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    patientId: uuid("patient_id").notNull(),
    practitionerId: uuid("practitioner_id").notNull(),
    appointmentId: uuid("appointment_id"),
    queueEntryId: uuid("queue_entry_id"),
    status: encounterStatusEnum("status").notNull().default("draft"),
    chiefComplaint: text("chief_complaint"),
    startedAt: timestamp("started_at", { withTimezone: true }).notNull().defaultNow(),
    completedAt: timestamp("completed_at", { withTimezone: true }),
    cancelledAt: timestamp("cancelled_at", { withTimezone: true }),
    cancelReason: text("cancel_reason"),
    createdByUserId: uuid("created_by_user_id"),
    finalizedAt: timestamp("finalized_at", { withTimezone: true }),
    finalizedByUserId: uuid("finalized_by_user_id"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("encounters_org_id_unique").on(t.organizationId, t.id),
    index("encounters_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "encounters_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "encounters_patient_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "encounters_practitioner_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.appointmentId],
      foreignColumns: [appointments.organizationId, appointments.id],
      name: "encounters_appointment_fk",
    }),
  ],
);

export const observations = pgTable(
  "observations",
  {
    id: id(),
    organizationId: organizationId(),
    encounterId: uuid("encounter_id").notNull(),
    patientId: uuid("patient_id").notNull(),
    observationSetId: uuid("observation_set_id"),
    code: text("code").notNull(),
    display: text("display").notNull(),
    valueText: text("value_text"),
    valueNumber: text("value_number"),
    unit: text("unit"),
    recordedByUserId: uuid("recorded_by_user_id"),
    recordedAt: timestamp("recorded_at", { withTimezone: true }).notNull().defaultNow(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    index("observations_encounter_idx").on(t.encounterId),
    foreignKey({
      columns: [t.organizationId, t.encounterId],
      foreignColumns: [encounters.organizationId, encounters.id],
      name: "observations_encounter_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "observations_patient_fk",
    }),
  ],
);

/** Versioned: amending creates a new row that supersedes the old one. */
export const clinicalNotes = pgTable(
  "clinical_notes",
  {
    id: id(),
    organizationId: organizationId(),
    encounterId: uuid("encounter_id").notNull(),
    patientId: uuid("patient_id").notNull(),
    authorUserId: uuid("author_user_id"),
    noteType: text("note_type").notNull().default("consultation"),
    status: clinicalNoteStatusEnum("status").notNull().default("draft"),
    content: jsonb("content").notNull().default({}),
    noteVersion: integer("note_version").notNull().default(1),
    supersedesId: uuid("supersedes_id"),
    amendmentReason: text("amendment_reason"),
    signedAt: timestamp("signed_at", { withTimezone: true }),
    signedByUserId: uuid("signed_by_user_id"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("clinical_notes_org_id_unique").on(t.organizationId, t.id),
    index("clinical_notes_encounter_idx").on(t.encounterId),
    foreignKey({
      columns: [t.organizationId, t.encounterId],
      foreignColumns: [encounters.organizationId, encounters.id],
      name: "clinical_notes_encounter_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "clinical_notes_patient_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Prescriptions                                                       */
/* ------------------------------------------------------------------ */

export const prescriptions = pgTable(
  "prescriptions",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    encounterId: uuid("encounter_id"),
    patientId: uuid("patient_id").notNull(),
    practitionerId: uuid("practitioner_id").notNull(),
    status: prescriptionStatusEnum("status").notNull().default("draft"),
    prescriptionNumber: text("prescription_number"),
    prescriptionVersion: integer("prescription_version").notNull().default(1),
    supersedesId: uuid("supersedes_id"),
    amendmentReason: text("amendment_reason"),
    allergyWarningConfirmed: boolean("allergy_warning_confirmed").notNull().default(false),
    createdByUserId: uuid("created_by_user_id"),
    advice: text("advice"),
    followUpDate: date("follow_up_date"),
    signedAt: timestamp("signed_at", { withTimezone: true }),
    signedByUserId: uuid("signed_by_user_id"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("prescriptions_org_id_unique").on(t.organizationId, t.id),
    index("prescriptions_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "prescriptions_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.encounterId],
      foreignColumns: [encounters.organizationId, encounters.id],
      name: "prescriptions_encounter_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "prescriptions_patient_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "prescriptions_practitioner_fk",
    }),
  ],
);

export const prescriptionItems = pgTable(
  "prescription_items",
  {
    id: id(),
    organizationId: organizationId(),
    prescriptionId: uuid("prescription_id").notNull(),
    medicineName: text("medicine_name").notNull(),
    genericName: text("generic_name"),
    strength: text("strength"),
    dosageForm: text("dosage_form"),
    doseInstruction: text("dose_instruction").notNull(),
    route: text("route").notNull().default("oral"),
    frequencyCode: text("frequency_code"),
    frequencyText: text("frequency_text"),
    foodTiming: text("food_timing").notNull().default("any_time"),
    durationDays: integer("duration_days"),
    quantity: integer("quantity"),
    notes: text("notes"),
    sortOrder: integer("sort_order").notNull().default(0),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    index("prescription_items_prescription_idx").on(t.prescriptionId),
    foreignKey({
      columns: [t.organizationId, t.prescriptionId],
      foreignColumns: [prescriptions.organizationId, prescriptions.id],
      name: "prescription_items_prescription_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Diagnostics                                                         */
/* ------------------------------------------------------------------ */

export const diagnosticCatalogItems = pgTable(
  "diagnostic_catalog_items",
  {
    id: id(),
    organizationId: organizationId(),
    code: text("code").notNull(),
    name: text("name").notNull(),
    category: text("category"),
    specimenType: text("specimen_type"),
    referenceRange: text("reference_range"),
    priceMinor: moneyMinor("price_minor"),
    currency: currency(),
    turnaroundHours: integer("turnaround_hours"),
    status: text("status").notNull().default("active"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("diagnostic_catalog_org_id_unique").on(t.organizationId, t.id),
    unique("diagnostic_catalog_org_code_unique").on(t.organizationId, t.code),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "diagnostic_catalog_organization_fk",
    }),
  ],
);

export const diagnosticOrders = pgTable(
  "diagnostic_orders",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    patientId: uuid("patient_id").notNull(),
    encounterId: uuid("encounter_id"),
    orderedByPractitionerId: uuid("ordered_by_practitioner_id"),
    orderedByUserId: uuid("ordered_by_user_id"),
    status: diagnosticStatusEnum("status").notNull().default("ordered"),
    priority: text("priority").notNull().default("routine"),
    clinicalIndication: text("clinical_indication"),
    cancelReason: text("cancel_reason"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("diagnostic_orders_org_id_unique").on(t.organizationId, t.id),
    index("diagnostic_orders_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "diagnostic_orders_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "diagnostic_orders_patient_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.encounterId],
      foreignColumns: [encounters.organizationId, encounters.id],
      name: "diagnostic_orders_encounter_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.orderedByPractitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "diagnostic_orders_practitioner_fk",
    }),
  ],
);

export const diagnosticOrderItems = pgTable(
  "diagnostic_order_items",
  {
    id: id(),
    organizationId: organizationId(),
    orderId: uuid("order_id").notNull(),
    catalogItemId: uuid("catalog_item_id").notNull(),
    status: diagnosticStatusEnum("status").notNull().default("ordered"),
    priceMinor: moneyMinor("price_minor"),
    currency: currency(),
    specimenId: text("specimen_id"),
    collectedByUserId: uuid("collected_by_user_id"),
    collectedAt: timestamp("collected_at", { withTimezone: true }),
    processingAt: timestamp("processing_at", { withTimezone: true }),
    completedAt: timestamp("completed_at", { withTimezone: true }),
    cancelReason: text("cancel_reason"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("diagnostic_order_items_org_id_unique").on(t.organizationId, t.id),
    foreignKey({
      columns: [t.organizationId, t.orderId],
      foreignColumns: [diagnosticOrders.organizationId, diagnosticOrders.id],
      name: "diagnostic_order_items_order_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.catalogItemId],
      foreignColumns: [diagnosticCatalogItems.organizationId, diagnosticCatalogItems.id],
      name: "diagnostic_order_items_catalog_fk",
    }),
  ],
);

export const diagnosticResults = pgTable(
  "diagnostic_results",
  {
    id: id(),
    organizationId: organizationId(),
    orderItemId: uuid("order_item_id").notNull(),
    patientId: uuid("patient_id").notNull(),
    status: diagnosticStatusEnum("status").notNull().default("processing"),
    resultStatus: text("result_status").notNull().default("entered"),
    resultValue: text("result_value"),
    numericValue: text("numeric_value"),
    resultUnit: text("result_unit"),
    referenceRange: text("reference_range"),
    flag: text("flag").notNull().default("normal"),
    interpretation: text("interpretation"),
    enteredByUserId: uuid("entered_by_user_id"),
    enteredAt: timestamp("entered_at", { withTimezone: true }),
    authorizedByUserId: uuid("authorized_by_user_id"),
    authorizedAt: timestamp("authorized_at", { withTimezone: true }),
    supersedesId: uuid("supersedes_id"),
    amendmentReason: text("amendment_reason"),
    resultVersion: integer("result_version").notNull().default(1),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    index("diagnostic_results_order_item_idx").on(t.orderItemId),
    foreignKey({
      columns: [t.organizationId, t.orderItemId],
      foreignColumns: [diagnosticOrderItems.organizationId, diagnosticOrderItems.id],
      name: "diagnostic_results_order_item_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "diagnostic_results_patient_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Billing: invoices, items, payments, refunds (integer minor units)   */
/* ------------------------------------------------------------------ */

export const invoices = pgTable(
  "invoices",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    patientId: uuid("patient_id").notNull(),
    encounterId: uuid("encounter_id"),
    appointmentId: uuid("appointment_id"),
    practitionerId: uuid("practitioner_id"),
    invoiceNumber: text("invoice_number"),
    status: invoiceStatusEnum("status").notNull().default("draft"),
    currency: currency(),
    subtotalMinor: moneyMinor("subtotal_minor"),
    discountMinor: moneyMinor("discount_minor").default(0),
    taxMinor: moneyMinor("tax_minor").default(0),
    totalMinor: moneyMinor("total_minor"),
    paidMinor: moneyMinor("paid_minor").default(0),
    adjustmentMinor: bigint("adjustment_minor", { mode: "number" }).notNull().default(0),
    issuedAt: timestamp("issued_at", { withTimezone: true }),
    voidReason: text("void_reason"),
    voidedAt: timestamp("voided_at", { withTimezone: true }),
    voidedByUserId: uuid("voided_by_user_id"),
    createdByUserId: uuid("created_by_user_id"),
    dueAt: timestamp("due_at", { withTimezone: true }),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("invoices_org_id_unique").on(t.organizationId, t.id),
    unique("invoices_org_number_unique").on(t.organizationId, t.invoiceNumber),
    index("invoices_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "invoices_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "invoices_patient_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.encounterId],
      foreignColumns: [encounters.organizationId, encounters.id],
      name: "invoices_encounter_fk",
    }),
  ],
);

export const invoiceItems = pgTable(
  "invoice_items",
  {
    id: id(),
    organizationId: organizationId(),
    invoiceId: uuid("invoice_id").notNull(),
    serviceCatalogItemId: uuid("service_catalog_item_id"),
    description: text("description").notNull(),
    itemType: text("item_type").notNull().default("service"),
    category: text("category").notNull().default("other"),
    quantity: integer("quantity").notNull().default(1),
    unitPriceMinor: moneyMinor("unit_price_minor"),
    lineTotalMinor: moneyMinor("line_total_minor"),
    discountMinor: moneyMinor("discount_minor").default(0),
    taxRateBps: integer("tax_rate_bps").notNull().default(0),
    taxMinor: moneyMinor("tax_minor").default(0),
    sourceType: text("source_type"),
    sourceId: uuid("source_id"),
    sortOrder: integer("sort_order").notNull().default(0),
    currency: currency(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    index("invoice_items_invoice_idx").on(t.invoiceId),
    foreignKey({
      columns: [t.organizationId, t.invoiceId],
      foreignColumns: [invoices.organizationId, invoices.id],
      name: "invoice_items_invoice_fk",
    }),
  ],
);

export const payments = pgTable(
  "payments",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: facilityId(),
    invoiceId: uuid("invoice_id").notNull(),
    patientId: uuid("patient_id").notNull(),
    method: paymentMethodEnum("method").notNull(),
    amountMinor: moneyMinor("amount_minor"),
    currency: currency(),
    reference: text("reference"),
    idempotencyKey: text("idempotency_key"),
    receivedByUserId: uuid("received_by_user_id"),
    receivedAt: timestamp("received_at", { withTimezone: true }).notNull().defaultNow(),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("payments_org_id_unique").on(t.organizationId, t.id),
    unique("payments_org_idempotency_unique").on(t.organizationId, t.idempotencyKey),
    index("payments_invoice_idx").on(t.invoiceId),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "payments_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.invoiceId],
      foreignColumns: [invoices.organizationId, invoices.id],
      name: "payments_invoice_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "payments_patient_fk",
    }),
  ],
);

export const refunds = pgTable(
  "refunds",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: uuid("facility_id"),
    paymentId: uuid("payment_id"),
    invoiceId: uuid("invoice_id").notNull(),
    amountMinor: moneyMinor("amount_minor"),
    currency: currency(),
    reason: text("reason").notNull(),
    status: text("status").notNull().default("requested"),
    method: paymentMethodEnum("method").notNull().default("cash"),
    returnReference: text("return_reference"),
    requestedByUserId: uuid("requested_by_user_id"),
    requestedAt: timestamp("requested_at", { withTimezone: true }).notNull().defaultNow(),
    approvedByUserId: uuid("approved_by_user_id"),
    decidedAt: timestamp("decided_at", { withTimezone: true }),
    decisionNote: text("decision_note"),
    refundedAt: timestamp("refunded_at", { withTimezone: true }),
    idempotencyKey: text("idempotency_key"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    index("refunds_payment_idx").on(t.paymentId),
    foreignKey({
      columns: [t.organizationId, t.paymentId],
      foreignColumns: [payments.organizationId, payments.id],
      name: "refunds_payment_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.invoiceId],
      foreignColumns: [invoices.organizationId, invoices.id],
      name: "refunds_invoice_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Documents, notifications, audit                                     */
/* ------------------------------------------------------------------ */

export const documents = pgTable(
  "documents",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: uuid("facility_id"),
    patientId: uuid("patient_id"),
    encounterId: uuid("encounter_id"),
    documentType: text("document_type").notNull(),
    title: text("title").notNull(),
    storageKey: text("storage_key").notNull(),
    mimeType: text("mime_type").notNull(),
    sizeBytes: bigint("size_bytes", { mode: "number" }).notNull(),
    checksumSha256: text("checksum_sha256"),
    uploadedByUserId: uuid("uploaded_by_user_id"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("documents_org_id_unique").on(t.organizationId, t.id),
    unique("documents_org_storage_key_unique").on(t.organizationId, t.storageKey),
    index("documents_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "documents_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "documents_patient_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.encounterId],
      foreignColumns: [encounters.organizationId, encounters.id],
      name: "documents_encounter_fk",
    }),
  ],
);

export const documentAccessLogs = pgTable(
  "document_access_logs",
  {
    id: id(),
    organizationId: organizationId(),
    documentId: uuid("document_id").notNull(),
    userId: uuid("user_id"),
    action: text("action").notNull(),
    ipAddress: text("ip_address"),
    createdAt: createdAt(),
  },
  (t) => [
    index("document_access_logs_document_idx").on(t.documentId),
    foreignKey({
      columns: [t.organizationId, t.documentId],
      foreignColumns: [documents.organizationId, documents.id],
      name: "document_access_logs_document_fk",
    }),
  ],
);

export const notifications = pgTable(
  "notifications",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: uuid("facility_id"),
    recipientUserId: uuid("recipient_user_id"),
    recipientPatientId: uuid("recipient_patient_id"),
    channel: notificationChannelEnum("channel").notNull(),
    status: notificationStatusEnum("status").notNull().default("pending"),
    templateCode: text("template_code").notNull(),
    title: text("title").notNull(),
    body: text("body").notNull(),
    payload: jsonb("payload").notNull().default({}),
    appointmentId: uuid("appointment_id"),
    dedupeKey: text("dedupe_key"),
    attemptCount: integer("attempt_count").notNull().default(0),
    maxAttempts: integer("max_attempts").notNull().default(5),
    nextAttemptAt: timestamp("next_attempt_at", { withTimezone: true }),
    lastAttemptAt: timestamp("last_attempt_at", { withTimezone: true }),
    deliveredAt: timestamp("delivered_at", { withTimezone: true }),
    failureReason: text("failure_reason"),
    recipientAddress: text("recipient_address"),
    critical: boolean("critical").notNull().default(false),
    scheduledAt: timestamp("scheduled_at", { withTimezone: true }),
    sentAt: timestamp("sent_at", { withTimezone: true }),
    readAt: timestamp("read_at", { withTimezone: true }),
    readByUserId: uuid("read_by_user_id"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("notifications_org_id_unique").on(t.organizationId, t.id),
    index("notifications_org_status_idx").on(t.organizationId, t.status),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "notifications_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.recipientPatientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "notifications_patient_fk",
    }),
  ],
);

/** Append-only: UPDATE/DELETE are revoked from the app role in SQL. */
export const auditLogs = pgTable(
  "audit_logs",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: uuid("facility_id"),
    actorUserId: uuid("actor_user_id"),
    action: text("action").notNull(),
    entityType: text("entity_type").notNull(),
    entityId: uuid("entity_id"),
    before: jsonb("before"),
    after: jsonb("after"),
    ipAddress: text("ip_address"),
    userAgent: text("user_agent"),
    requestId: text("request_id"),
    createdAt: createdAt(),
  },
  (t) => [
    index("audit_logs_org_created_idx").on(t.organizationId, t.createdAt),
    index("audit_logs_entity_idx").on(t.entityType, t.entityId),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "audit_logs_organization_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "audit_logs_facility_fk",
    }),
  ],
);

/**
 * Tables that must have RLS enabled+forced with an organization policy
 * in migration 0002. The unit test cross-checks this list against the
 * migration SQL so a new tenant table cannot silently miss RLS.
 * organizations itself is scoped by id; roles/role_permissions allow
 * system rows (organization_id IS NULL) to be read.
 */
export const TENANT_TABLES = [
  "organizations",
  "facilities",
  "departments",
  "rooms",
  "organization_memberships",
  "roles",
  "role_permissions",
  "membership_roles",
  "patients",
  "patient_contacts",
  "patient_identifiers",
  "patient_allergies",
  "practitioners",
  "practitioner_facilities",
  "practitioner_availability",
  "appointments",
  "appointment_status_history",
  "queues",
  "queue_entries",
  "encounters",
  "observations",
  "clinical_notes",
  "prescriptions",
  "prescription_items",
  "diagnostic_catalog_items",
  "diagnostic_orders",
  "diagnostic_order_items",
  "diagnostic_results",
  "invoices",
  "invoice_items",
  "payments",
  "refunds",
  "documents",
  "document_access_logs",
  "notifications",
  "audit_logs",
  "patient_number_sequences",
  "patient_conditions",
  "patient_medical_history",
  "practitioner_credentials",
  "practitioner_exceptions",
  "practitioner_capacity_rules",
  "organization_modules",
  "queue_token_sequences",
  "prescription_number_sequences",
  "service_catalog_items",
  "invoice_number_sequences",
  "invoice_adjustments",
  "notification_attempts",
  "patient_notification_preferences",
  "report_export_jobs",
  "data_export_requests",
] as const;

/** Global catalogs with no organization_id; protected by grants. */
export const GLOBAL_TABLES = [
  "users",
  "permissions",
  "user_sessions",
  "auth_tokens",
  "user_mfa",
] as const;

/* ------------------------------------------------------------------ */
/* Auth sessions, tokens, MFA, modules (migration 0003)                */
/* user_sessions/auth_tokens/user_mfa are global auth tables: lookup   */
/* is by hashed token or authenticated user id, before/without a      */
/* tenant context. organization_modules is a tenant table with RLS.    */
/* ------------------------------------------------------------------ */

export const userSessions = pgTable("user_sessions", {
  id: id(),
  userId: uuid("user_id").notNull(),
  organizationId: organizationId(),
  membershipId: uuid("membership_id").notNull(),
  familyId: uuid("family_id").notNull(),
  refreshTokenHash: text("refresh_token_hash").notNull().unique(),
  status: text("status").notNull().default("active"),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  revokedAt: timestamp("revoked_at", { withTimezone: true }),
  replacedById: uuid("replaced_by_id"),
  ipAddress: text("ip_address"),
  userAgent: text("user_agent"),
  lastUsedAt: timestamp("last_used_at", { withTimezone: true }),
  createdAt: createdAt(),
});

export const authTokens = pgTable("auth_tokens", {
  id: id(),
  purpose: text("purpose").notNull(),
  userId: uuid("user_id"),
  organizationId: uuid("organization_id"),
  membershipId: uuid("membership_id"),
  tokenHash: text("token_hash").notNull().unique(),
  payload: jsonb("payload").notNull().default({}),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  consumedAt: timestamp("consumed_at", { withTimezone: true }),
  createdAt: createdAt(),
});

export const userMfa = pgTable("user_mfa", {
  userId: uuid("user_id").primaryKey(),
  secretEncrypted: text("secret_encrypted").notNull(),
  enabled: boolean("enabled").notNull().default(false),
  recoveryCodeHashes: jsonb("recovery_code_hashes").notNull().default([]),
  confirmedAt: timestamp("confirmed_at", { withTimezone: true }),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

export const organizationModules = pgTable(
  "organization_modules",
  {
    id: id(),
    organizationId: organizationId(),
    moduleCode: text("module_code").notNull(),
    enabled: boolean("enabled").notNull().default(true),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("organization_modules_org_module_unique").on(t.organizationId, t.moduleCode),
    foreignKey({
      columns: [t.organizationId],
      foreignColumns: [organizations.id],
      name: "organization_modules_organization_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Phase 4: conditions/history, patient numbers, credentials,         */
/* leave/exceptions, capacity rules (migration 0004)                   */
/* ------------------------------------------------------------------ */

export const patientNumberSequences = pgTable("patient_number_sequences", {
  organizationId: uuid("organization_id").primaryKey(),
  nextValue: bigint("next_value", { mode: "number" }).notNull().default(1),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

export const patientConditions = pgTable(
  "patient_conditions",
  {
    id: id(),
    organizationId: organizationId(),
    patientId: uuid("patient_id").notNull(),
    name: text("name").notNull(),
    code: text("code"),
    status: text("status").notNull().default("active"),
    diagnosedOn: date("diagnosed_on"),
    notes: text("notes"),
    recordedByUserId: uuid("recorded_by_user_id"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    index("patient_conditions_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "patient_conditions_patient_fk",
    }),
  ],
);

export const patientMedicalHistory = pgTable(
  "patient_medical_history",
  {
    id: id(),
    organizationId: organizationId(),
    patientId: uuid("patient_id").notNull(),
    category: text("category").notNull(),
    title: text("title").notNull(),
    description: text("description"),
    occurredOn: date("occurred_on"),
    recordedByUserId: uuid("recorded_by_user_id"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    index("patient_medical_history_patient_idx").on(t.organizationId, t.patientId),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "patient_medical_history_patient_fk",
    }),
  ],
);

export const practitionerCredentials = pgTable(
  "practitioner_credentials",
  {
    id: id(),
    organizationId: organizationId(),
    practitionerId: uuid("practitioner_id").notNull(),
    credentialType: text("credential_type").notNull(),
    credentialNumber: text("credential_number").notNull(),
    issuingAuthority: text("issuing_authority"),
    issuedOn: date("issued_on"),
    expiresOn: date("expires_on"),
    verified: boolean("verified").notNull().default(false),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("practitioner_credentials_unique").on(
      t.organizationId,
      t.practitionerId,
      t.credentialType,
      t.credentialNumber,
    ),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "practitioner_credentials_practitioner_fk",
    }),
  ],
);

export const practitionerExceptions = pgTable(
  "practitioner_exceptions",
  {
    id: id(),
    organizationId: organizationId(),
    practitionerId: uuid("practitioner_id").notNull(),
    facilityId: uuid("facility_id"),
    kind: text("kind").notNull(),
    startsOn: date("starts_on").notNull(),
    endsOn: date("ends_on").notNull(),
    startsAt: time("starts_at"),
    endsAt: time("ends_at"),
    reason: text("reason"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    index("practitioner_exceptions_lookup_idx").on(
      t.organizationId,
      t.practitionerId,
      t.startsOn,
      t.endsOn,
    ),
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "practitioner_exceptions_practitioner_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "practitioner_exceptions_facility_fk",
    }),
  ],
);

export const practitionerCapacityRules = pgTable(
  "practitioner_capacity_rules",
  {
    id: id(),
    organizationId: organizationId(),
    practitionerId: uuid("practitioner_id").notNull(),
    facilityId: uuid("facility_id"),
    maxPerSession: integer("max_per_session"),
    maxPerDay: integer("max_per_day"),
    effectiveFrom: date("effective_from"),
    effectiveTo: date("effective_to"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    foreignKey({
      columns: [t.organizationId, t.practitionerId],
      foreignColumns: [practitioners.organizationId, practitioners.id],
      name: "practitioner_capacity_rules_practitioner_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "practitioner_capacity_rules_facility_fk",
    }),
  ],
);

/* ------------------------------------------------------------------ */
/* Phase 5: atomic queue token sequences (migration 0005)              */
/* ------------------------------------------------------------------ */

export const queueTokenSequences = pgTable(
  "queue_token_sequences",
  {
    organizationId: organizationId(),
    queueId: uuid("queue_id").notNull(),
    nextValue: bigint("next_value", { mode: "number" }).notNull().default(1),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    foreignKey({
      columns: [t.organizationId, t.queueId],
      foreignColumns: [queues.organizationId, queues.id],
      name: "queue_token_sequences_queue_fk",
    }),
  ],
);

/* Prescription numbers: atomic per-organization sequence (0006). */
export const prescriptionNumberSequences = pgTable("prescription_number_sequences", {
  organizationId: uuid("organization_id").primaryKey(),
  nextValue: bigint("next_value", { mode: "number" }).notNull().default(1),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

/* ------------------------------------------------------------------ */
/* Phase 7: billing catalog, adjustments, notification delivery,     */
/* export jobs, data export requests (migration 0007)                 */
/* ------------------------------------------------------------------ */

export const serviceCatalogItems = pgTable(
  "service_catalog_items",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: uuid("facility_id"),
    code: text("code").notNull(),
    name: text("name").notNull(),
    category: text("category").notNull(),
    priceMinor: moneyMinor("price_minor"),
    currency: currency(),
    taxRateBps: integer("tax_rate_bps").notNull().default(0),
    diagnosticCatalogItemId: uuid("diagnostic_catalog_item_id"),
    status: text("status").notNull().default("active"),
    version: version(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
    deletedAt: deletedAt(),
  },
  (t) => [
    unique("service_catalog_items_org_id_unique").on(t.organizationId, t.id),
    unique("service_catalog_items_org_code_unique").on(t.organizationId, t.code),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "service_catalog_items_facility_fk",
    }),
    foreignKey({
      columns: [t.organizationId, t.diagnosticCatalogItemId],
      foreignColumns: [diagnosticCatalogItems.organizationId, diagnosticCatalogItems.id],
      name: "service_catalog_items_diagnostic_fk",
    }),
  ],
);

export const invoiceNumberSequences = pgTable("invoice_number_sequences", {
  organizationId: uuid("organization_id").primaryKey(),
  nextValue: bigint("next_value", { mode: "number" }).notNull().default(1),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

export const invoiceAdjustments = pgTable(
  "invoice_adjustments",
  {
    id: id(),
    organizationId: organizationId(),
    invoiceId: uuid("invoice_id").notNull(),
    kind: text("kind").notNull(),
    amountMinor: moneyMinor("amount_minor"),
    currency: currency(),
    reason: text("reason").notNull(),
    createdByUserId: uuid("created_by_user_id"),
    createdAt: createdAt(),
  },
  (t) => [
    unique("invoice_adjustments_org_id_unique").on(t.organizationId, t.id),
    foreignKey({
      columns: [t.organizationId, t.invoiceId],
      foreignColumns: [invoices.organizationId, invoices.id],
      name: "invoice_adjustments_invoice_fk",
    }),
  ],
);

export const notificationAttempts = pgTable(
  "notification_attempts",
  {
    id: id(),
    organizationId: organizationId(),
    notificationId: uuid("notification_id").notNull(),
    attemptNumber: integer("attempt_number").notNull(),
    status: text("status").notNull(),
    provider: text("provider").notNull(),
    error: text("error"),
    attemptedAt: timestamp("attempted_at", { withTimezone: true }).notNull().defaultNow(),
  },
  (t) => [
    unique("notification_attempts_org_id_unique").on(t.organizationId, t.id),
    foreignKey({
      columns: [t.organizationId, t.notificationId],
      foreignColumns: [notifications.organizationId, notifications.id],
      name: "notification_attempts_notification_fk",
    }),
  ],
);

export const patientNotificationPreferences = pgTable(
  "patient_notification_preferences",
  {
    id: id(),
    organizationId: organizationId(),
    patientId: uuid("patient_id").notNull(),
    channel: notificationChannelEnum("channel").notNull(),
    optedOut: boolean("opted_out").notNull().default(false),
    updatedByUserId: uuid("updated_by_user_id"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("patient_notification_preferences_org_id_unique").on(t.organizationId, t.id),
    unique("patient_notification_preferences_unique").on(t.organizationId, t.patientId, t.channel),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "patient_notification_preferences_patient_fk",
    }),
  ],
);

export const reportExportJobs = pgTable(
  "report_export_jobs",
  {
    id: id(),
    organizationId: organizationId(),
    facilityId: uuid("facility_id"),
    requestedByUserId: uuid("requested_by_user_id"),
    reportType: text("report_type").notNull(),
    format: text("format").notNull().default("csv"),
    params: jsonb("params").notNull().default({}),
    status: text("status").notNull().default("pending"),
    resultContent: text("result_content"),
    resultSizeBytes: bigint("result_size_bytes", { mode: "number" }),
    rowCount: integer("row_count"),
    error: text("error"),
    createdAt: createdAt(),
    startedAt: timestamp("started_at", { withTimezone: true }),
    completedAt: timestamp("completed_at", { withTimezone: true }),
  },
  (t) => [
    unique("report_export_jobs_org_id_unique").on(t.organizationId, t.id),
    foreignKey({
      columns: [t.organizationId, t.facilityId],
      foreignColumns: [facilities.organizationId, facilities.id],
      name: "report_export_jobs_facility_fk",
    }),
  ],
);

export const dataExportRequests = pgTable(
  "data_export_requests",
  {
    id: id(),
    organizationId: organizationId(),
    patientId: uuid("patient_id"),
    scope: text("scope").notNull(),
    status: text("status").notNull().default("requested"),
    reason: text("reason"),
    requestedByUserId: uuid("requested_by_user_id"),
    decidedByUserId: uuid("decided_by_user_id"),
    decidedAt: timestamp("decided_at", { withTimezone: true }),
    decisionNote: text("decision_note"),
    bundle: jsonb("bundle"),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (t) => [
    unique("data_export_requests_org_id_unique").on(t.organizationId, t.id),
    foreignKey({
      columns: [t.organizationId, t.patientId],
      foreignColumns: [patients.organizationId, patients.id],
      name: "data_export_requests_patient_fk",
    }),
  ],
);
