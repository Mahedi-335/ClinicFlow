-- ClinicFlow migration 0001: core multi-tenant schema.
-- Rules: UUID primary keys, organization_id on every tenant-owned
-- table, facility_id where facility-scoped, composite foreign keys
-- (organization_id, parent_id) -> (organization_id, id) so rows can
-- never reference another organization's records, money as integer
-- minor units + currency code, timestamptz everywhere.
-- Row-Level Security lives in migration 0002.

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TYPE facility_type AS ENUM (
  'single_doctor_chamber', 'multi_doctor_clinic', 'general_practice',
  'specialty_clinic', 'polyclinic', 'diagnostic_center',
  'outpatient_center', 'multi_branch_network'
);
CREATE TYPE membership_status AS ENUM ('invited', 'active', 'suspended', 'revoked');
CREATE TYPE appointment_status AS ENUM (
  'requested', 'confirmed', 'checked_in', 'in_progress',
  'completed', 'cancelled', 'no_show'
);
CREATE TYPE queue_status AS ENUM ('open', 'paused', 'closed');
CREATE TYPE queue_entry_status AS ENUM (
  'waiting', 'called', 'serving', 'skipped', 'completed', 'cancelled'
);
CREATE TYPE encounter_status AS ENUM (
  'draft', 'in_progress', 'finalized', 'amended', 'cancelled'
);
CREATE TYPE clinical_note_status AS ENUM ('draft', 'final', 'amended', 'superseded');
CREATE TYPE prescription_status AS ENUM ('draft', 'signed', 'amended', 'cancelled');
CREATE TYPE diagnostic_status AS ENUM (
  'ordered', 'collected', 'processing', 'completed', 'reviewed', 'cancelled'
);
CREATE TYPE invoice_status AS ENUM (
  'draft', 'issued', 'partially_paid', 'paid', 'void', 'refunded'
);
CREATE TYPE payment_method AS ENUM (
  'cash', 'card', 'mobile_banking', 'bank_transfer', 'other'
);
CREATE TYPE notification_channel AS ENUM ('in_app', 'sms', 'email', 'push');
CREATE TYPE notification_status AS ENUM ('pending', 'sent', 'failed', 'read');

-- Shared updated_at trigger.
CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TABLE organizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  slug text NOT NULL UNIQUE,
  timezone text NOT NULL DEFAULT 'Asia/Dhaka',
  default_currency char(3) NOT NULL DEFAULT 'BDT',
  default_locale text NOT NULL DEFAULT 'en',
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz
);

CREATE TABLE facilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  name text NOT NULL,
  code text NOT NULL,
  type facility_type NOT NULL,
  address_line text,
  city text,
  country_code char(2) NOT NULL DEFAULT 'BD',
  phone text,
  timezone text NOT NULL DEFAULT 'Asia/Dhaka',
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT facilities_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT facilities_org_code_unique UNIQUE (organization_id, code)
);

CREATE TABLE departments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  name text NOT NULL,
  code text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT departments_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT departments_facility_code_unique UNIQUE (facility_id, code),
  CONSTRAINT departments_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id)
);

CREATE TABLE rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  department_id uuid,
  name text NOT NULL,
  code text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT rooms_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT rooms_facility_code_unique UNIQUE (facility_id, code),
  CONSTRAINT rooms_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT rooms_department_fk
    FOREIGN KEY (organization_id, department_id)
    REFERENCES departments (organization_id, id)
);

-- Global identity catalog: a user may belong to many organizations;
-- access exists only through organization_memberships.
CREATE TABLE users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email text NOT NULL,
  password_hash text,
  display_name text NOT NULL,
  phone text,
  mfa_enabled boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'active',
  last_login_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz
);
CREATE UNIQUE INDEX users_email_lower_unique ON users (lower(email));

CREATE TABLE organization_memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  user_id uuid NOT NULL REFERENCES users (id),
  status membership_status NOT NULL DEFAULT 'invited',
  joined_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT memberships_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT memberships_org_user_unique UNIQUE (organization_id, user_id)
);

-- organization_id NULL = system role available to every clinic.
CREATE TABLE roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid REFERENCES organizations (id),
  code text NOT NULL,
  name text NOT NULL,
  is_system boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX roles_system_code_unique
  ON roles (code) WHERE organization_id IS NULL;
CREATE UNIQUE INDEX roles_org_code_unique
  ON roles (organization_id, code) WHERE organization_id IS NOT NULL;

CREATE TABLE permissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  description text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE role_permissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid,
  role_id uuid NOT NULL REFERENCES roles (id),
  permission_id uuid NOT NULL REFERENCES permissions (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT role_permissions_unique UNIQUE (role_id, permission_id)
);

CREATE TABLE membership_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  membership_id uuid NOT NULL,
  role_id uuid NOT NULL REFERENCES roles (id),
  facility_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT membership_roles_membership_fk
    FOREIGN KEY (organization_id, membership_id)
    REFERENCES organization_memberships (organization_id, id),
  CONSTRAINT membership_roles_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id)
);
CREATE INDEX membership_roles_membership_idx
  ON membership_roles (membership_id);
CREATE UNIQUE INDEX membership_roles_unique
  ON membership_roles (
    membership_id, role_id,
    COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid)
  );

CREATE TABLE patients (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  patient_number text NOT NULL,
  full_name text NOT NULL,
  date_of_birth date,
  sex text,
  blood_group text,
  phone text,
  email text,
  address_line text,
  city text,
  emergency_contact_name text,
  emergency_contact_phone text,
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT patients_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT patients_org_number_unique UNIQUE (organization_id, patient_number)
);
CREATE INDEX patients_org_name_idx ON patients (organization_id, full_name);
CREATE INDEX patients_org_phone_idx ON patients (organization_id, phone);

CREATE TABLE patient_contacts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  contact_type text NOT NULL,
  value text NOT NULL,
  is_primary boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT patient_contacts_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);

CREATE TABLE patient_identifiers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  identifier_type text NOT NULL,
  identifier_value text NOT NULL,
  issuing_authority text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT patient_identifiers_org_type_value_unique
    UNIQUE (organization_id, identifier_type, identifier_value),
  CONSTRAINT patient_identifiers_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);

CREATE TABLE patient_allergies (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  substance text NOT NULL,
  reaction text,
  severity text,
  recorded_by_user_id uuid REFERENCES users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT patient_allergies_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);

CREATE TABLE practitioners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  user_id uuid REFERENCES users (id),
  full_name text NOT NULL,
  title text,
  specialty text,
  registration_number text,
  phone text,
  email text,
  consultation_fee_minor bigint
    CHECK (consultation_fee_minor IS NULL OR consultation_fee_minor >= 0),
  consultation_fee_currency char(3),
  status text NOT NULL DEFAULT 'active',
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT practitioners_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT practitioners_org_registration_unique
    UNIQUE (organization_id, registration_number)
);

CREATE TABLE practitioner_facilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  department_id uuid,
  is_primary boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT practitioner_facilities_unique
    UNIQUE (practitioner_id, facility_id),
  CONSTRAINT practitioner_facilities_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id),
  CONSTRAINT practitioner_facilities_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT practitioner_facilities_department_fk
    FOREIGN KEY (organization_id, department_id)
    REFERENCES departments (organization_id, id)
);

CREATE TABLE practitioner_availability (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  day_of_week integer NOT NULL CHECK (day_of_week BETWEEN 0 AND 6),
  starts_at time NOT NULL,
  ends_at time NOT NULL,
  slot_minutes integer NOT NULL DEFAULT 15 CHECK (slot_minutes > 0),
  max_patients integer CHECK (max_patients IS NULL OR max_patients > 0),
  effective_from date,
  effective_to date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT practitioner_availability_time_check CHECK (ends_at > starts_at),
  CONSTRAINT practitioner_availability_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id),
  CONSTRAINT practitioner_availability_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id)
);
CREATE INDEX practitioner_availability_lookup_idx
  ON practitioner_availability (organization_id, practitioner_id, day_of_week);

CREATE TABLE appointments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  department_id uuid,
  room_id uuid,
  status appointment_status NOT NULL DEFAULT 'requested',
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  reason text,
  source text NOT NULL DEFAULT 'reception',
  created_by_user_id uuid REFERENCES users (id),
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT appointments_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT appointments_time_check CHECK (ends_at > starts_at),
  -- A practitioner cannot have two overlapping active appointments.
  CONSTRAINT appointments_practitioner_no_overlap
    EXCLUDE USING gist (
      practitioner_id WITH =,
      tstzrange(starts_at, ends_at) WITH &&
    )
    WHERE (status IN ('requested', 'confirmed', 'checked_in', 'in_progress')
           AND deleted_at IS NULL),
  CONSTRAINT appointments_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT appointments_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT appointments_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id),
  CONSTRAINT appointments_department_fk
    FOREIGN KEY (organization_id, department_id)
    REFERENCES departments (organization_id, id),
  CONSTRAINT appointments_room_fk
    FOREIGN KEY (organization_id, room_id)
    REFERENCES rooms (organization_id, id)
);
CREATE INDEX appointments_facility_starts_idx
  ON appointments (facility_id, starts_at);
CREATE INDEX appointments_patient_idx
  ON appointments (organization_id, patient_id);

CREATE TABLE appointment_status_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  appointment_id uuid NOT NULL,
  from_status appointment_status,
  to_status appointment_status NOT NULL,
  changed_by_user_id uuid REFERENCES users (id),
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT appointment_status_history_appointment_fk
    FOREIGN KEY (organization_id, appointment_id)
    REFERENCES appointments (organization_id, id)
);
CREATE INDEX appointment_status_history_appointment_idx
  ON appointment_status_history (appointment_id);

CREATE TABLE queues (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  practitioner_id uuid,
  department_id uuid,
  service_date date NOT NULL,
  status queue_status NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT queues_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT queues_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT queues_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id),
  CONSTRAINT queues_department_fk
    FOREIGN KEY (organization_id, department_id)
    REFERENCES departments (organization_id, id)
);
CREATE INDEX queues_facility_date_idx ON queues (facility_id, service_date);

CREATE TABLE queue_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  queue_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  appointment_id uuid,
  token_number integer NOT NULL CHECK (token_number > 0),
  service_date date NOT NULL,
  status queue_entry_status NOT NULL DEFAULT 'waiting',
  priority integer NOT NULL DEFAULT 0,
  checked_in_at timestamptz NOT NULL DEFAULT now(),
  called_at timestamptz,
  completed_at timestamptz,
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT queue_entries_org_id_unique UNIQUE (organization_id, id),
  -- Token numbers are unique per facility, day and queue.
  CONSTRAINT queue_entries_token_unique
    UNIQUE (facility_id, service_date, queue_id, token_number),
  CONSTRAINT queue_entries_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT queue_entries_queue_fk
    FOREIGN KEY (organization_id, queue_id)
    REFERENCES queues (organization_id, id),
  CONSTRAINT queue_entries_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT queue_entries_appointment_fk
    FOREIGN KEY (organization_id, appointment_id)
    REFERENCES appointments (organization_id, id)
);
CREATE INDEX queue_entries_queue_status_idx
  ON queue_entries (queue_id, status);

CREATE TABLE encounters (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  appointment_id uuid,
  status encounter_status NOT NULL DEFAULT 'draft',
  chief_complaint text,
  started_at timestamptz NOT NULL DEFAULT now(),
  finalized_at timestamptz,
  finalized_by_user_id uuid REFERENCES users (id),
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT encounters_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT encounters_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT encounters_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT encounters_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id),
  CONSTRAINT encounters_appointment_fk
    FOREIGN KEY (organization_id, appointment_id)
    REFERENCES appointments (organization_id, id)
);
CREATE INDEX encounters_patient_idx ON encounters (organization_id, patient_id);

CREATE TABLE observations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  encounter_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  code text NOT NULL,
  display text NOT NULL,
  value_text text,
  value_number text,
  unit text,
  recorded_by_user_id uuid REFERENCES users (id),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT observations_encounter_fk
    FOREIGN KEY (organization_id, encounter_id)
    REFERENCES encounters (organization_id, id),
  CONSTRAINT observations_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);
CREATE INDEX observations_encounter_idx ON observations (encounter_id);

-- Versioned notes: amendment inserts a new row superseding the old.
CREATE TABLE clinical_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  encounter_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  author_user_id uuid REFERENCES users (id),
  note_type text NOT NULL DEFAULT 'consultation',
  status clinical_note_status NOT NULL DEFAULT 'draft',
  content jsonb NOT NULL DEFAULT '{}'::jsonb,
  note_version integer NOT NULL DEFAULT 1 CHECK (note_version > 0),
  supersedes_id uuid,
  signed_at timestamptz,
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT clinical_notes_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT clinical_notes_encounter_fk
    FOREIGN KEY (organization_id, encounter_id)
    REFERENCES encounters (organization_id, id),
  CONSTRAINT clinical_notes_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT clinical_notes_supersedes_fk
    FOREIGN KEY (organization_id, supersedes_id)
    REFERENCES clinical_notes (organization_id, id)
);
CREATE INDEX clinical_notes_encounter_idx ON clinical_notes (encounter_id);

CREATE TABLE prescriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  encounter_id uuid,
  patient_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  status prescription_status NOT NULL DEFAULT 'draft',
  advice text,
  follow_up_date date,
  signed_at timestamptz,
  signed_by_user_id uuid REFERENCES users (id),
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT prescriptions_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT prescriptions_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT prescriptions_encounter_fk
    FOREIGN KEY (organization_id, encounter_id)
    REFERENCES encounters (organization_id, id),
  CONSTRAINT prescriptions_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT prescriptions_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id)
);
CREATE INDEX prescriptions_patient_idx
  ON prescriptions (organization_id, patient_id);

CREATE TABLE prescription_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  prescription_id uuid NOT NULL,
  medicine_name text NOT NULL,
  generic_name text,
  strength text,
  dosage_form text,
  dose_instruction text NOT NULL,
  duration_days integer CHECK (duration_days IS NULL OR duration_days > 0),
  quantity integer CHECK (quantity IS NULL OR quantity > 0),
  notes text,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT prescription_items_prescription_fk
    FOREIGN KEY (organization_id, prescription_id)
    REFERENCES prescriptions (organization_id, id)
);
CREATE INDEX prescription_items_prescription_idx
  ON prescription_items (prescription_id);

CREATE TABLE diagnostic_catalog_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  code text NOT NULL,
  name text NOT NULL,
  category text,
  price_minor bigint NOT NULL CHECK (price_minor >= 0),
  currency char(3) NOT NULL,
  turnaround_hours integer
    CHECK (turnaround_hours IS NULL OR turnaround_hours > 0),
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT diagnostic_catalog_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT diagnostic_catalog_org_code_unique UNIQUE (organization_id, code)
);

CREATE TABLE diagnostic_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  encounter_id uuid,
  ordered_by_practitioner_id uuid,
  status diagnostic_status NOT NULL DEFAULT 'ordered',
  priority text NOT NULL DEFAULT 'routine',
  clinical_indication text,
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT diagnostic_orders_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT diagnostic_orders_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT diagnostic_orders_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT diagnostic_orders_encounter_fk
    FOREIGN KEY (organization_id, encounter_id)
    REFERENCES encounters (organization_id, id),
  CONSTRAINT diagnostic_orders_practitioner_fk
    FOREIGN KEY (organization_id, ordered_by_practitioner_id)
    REFERENCES practitioners (organization_id, id)
);
CREATE INDEX diagnostic_orders_patient_idx
  ON diagnostic_orders (organization_id, patient_id);

CREATE TABLE diagnostic_order_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  order_id uuid NOT NULL,
  catalog_item_id uuid NOT NULL,
  status diagnostic_status NOT NULL DEFAULT 'ordered',
  price_minor bigint NOT NULL CHECK (price_minor >= 0),
  currency char(3) NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT diagnostic_order_items_org_id_unique
    UNIQUE (organization_id, id),
  CONSTRAINT diagnostic_order_items_order_fk
    FOREIGN KEY (organization_id, order_id)
    REFERENCES diagnostic_orders (organization_id, id),
  CONSTRAINT diagnostic_order_items_catalog_fk
    FOREIGN KEY (organization_id, catalog_item_id)
    REFERENCES diagnostic_catalog_items (organization_id, id)
);

CREATE TABLE diagnostic_results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  order_item_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  status diagnostic_status NOT NULL DEFAULT 'processing',
  result_value text,
  result_unit text,
  reference_range text,
  interpretation text,
  entered_by_user_id uuid REFERENCES users (id),
  authorized_by_user_id uuid REFERENCES users (id),
  authorized_at timestamptz,
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT diagnostic_results_order_item_fk
    FOREIGN KEY (organization_id, order_item_id)
    REFERENCES diagnostic_order_items (organization_id, id),
  CONSTRAINT diagnostic_results_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);
CREATE INDEX diagnostic_results_order_item_idx
  ON diagnostic_results (order_item_id);

CREATE TABLE invoices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  encounter_id uuid,
  invoice_number text NOT NULL,
  status invoice_status NOT NULL DEFAULT 'draft',
  currency char(3) NOT NULL,
  subtotal_minor bigint NOT NULL CHECK (subtotal_minor >= 0),
  discount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_minor >= 0),
  tax_minor bigint NOT NULL DEFAULT 0 CHECK (tax_minor >= 0),
  total_minor bigint NOT NULL CHECK (total_minor >= 0),
  paid_minor bigint NOT NULL DEFAULT 0 CHECK (paid_minor >= 0),
  issued_at timestamptz,
  due_at timestamptz,
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT invoices_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT invoices_org_number_unique UNIQUE (organization_id, invoice_number),
  CONSTRAINT invoices_total_check
    CHECK (total_minor = subtotal_minor - discount_minor + tax_minor),
  CONSTRAINT invoices_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT invoices_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT invoices_encounter_fk
    FOREIGN KEY (organization_id, encounter_id)
    REFERENCES encounters (organization_id, id)
);
CREATE INDEX invoices_patient_idx ON invoices (organization_id, patient_id);

CREATE TABLE invoice_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  invoice_id uuid NOT NULL,
  description text NOT NULL,
  item_type text NOT NULL DEFAULT 'service',
  quantity integer NOT NULL DEFAULT 1 CHECK (quantity > 0),
  unit_price_minor bigint NOT NULL CHECK (unit_price_minor >= 0),
  line_total_minor bigint NOT NULL CHECK (line_total_minor >= 0),
  currency char(3) NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT invoice_items_line_total_check
    CHECK (line_total_minor = quantity * unit_price_minor),
  CONSTRAINT invoice_items_invoice_fk
    FOREIGN KEY (organization_id, invoice_id)
    REFERENCES invoices (organization_id, id)
);
CREATE INDEX invoice_items_invoice_idx ON invoice_items (invoice_id);

CREATE TABLE payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid NOT NULL,
  invoice_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  method payment_method NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL,
  reference text,
  idempotency_key text,
  received_by_user_id uuid REFERENCES users (id),
  received_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT payments_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT payments_org_idempotency_unique
    UNIQUE (organization_id, idempotency_key),
  CONSTRAINT payments_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT payments_invoice_fk
    FOREIGN KEY (organization_id, invoice_id)
    REFERENCES invoices (organization_id, id),
  CONSTRAINT payments_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);
CREATE INDEX payments_invoice_idx ON payments (invoice_id);

CREATE TABLE refunds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  payment_id uuid NOT NULL,
  invoice_id uuid NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL,
  reason text NOT NULL,
  approved_by_user_id uuid REFERENCES users (id),
  refunded_at timestamptz,
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT refunds_payment_fk
    FOREIGN KEY (organization_id, payment_id)
    REFERENCES payments (organization_id, id),
  CONSTRAINT refunds_invoice_fk
    FOREIGN KEY (organization_id, invoice_id)
    REFERENCES invoices (organization_id, id)
);
CREATE INDEX refunds_payment_idx ON refunds (payment_id);

CREATE TABLE documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid,
  patient_id uuid,
  encounter_id uuid,
  document_type text NOT NULL,
  title text NOT NULL,
  storage_key text NOT NULL,
  mime_type text NOT NULL,
  size_bytes bigint NOT NULL CHECK (size_bytes >= 0),
  checksum_sha256 text,
  uploaded_by_user_id uuid REFERENCES users (id),
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT documents_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT documents_org_storage_key_unique
    UNIQUE (organization_id, storage_key),
  CONSTRAINT documents_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT documents_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id),
  CONSTRAINT documents_encounter_fk
    FOREIGN KEY (organization_id, encounter_id)
    REFERENCES encounters (organization_id, id)
);
CREATE INDEX documents_patient_idx ON documents (organization_id, patient_id);

CREATE TABLE document_access_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  document_id uuid NOT NULL,
  user_id uuid REFERENCES users (id),
  action text NOT NULL,
  ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT document_access_logs_document_fk
    FOREIGN KEY (organization_id, document_id)
    REFERENCES documents (organization_id, id)
);
CREATE INDEX document_access_logs_document_idx
  ON document_access_logs (document_id);

CREATE TABLE notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  facility_id uuid,
  recipient_user_id uuid REFERENCES users (id),
  recipient_patient_id uuid,
  channel notification_channel NOT NULL,
  status notification_status NOT NULL DEFAULT 'pending',
  template_code text NOT NULL,
  title text NOT NULL,
  body text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  scheduled_at timestamptz,
  sent_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT notifications_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT notifications_patient_fk
    FOREIGN KEY (organization_id, recipient_patient_id)
    REFERENCES patients (organization_id, id)
);
CREATE INDEX notifications_org_status_idx
  ON notifications (organization_id, status);

-- Append-only audit log; UPDATE/DELETE revoked from app role in 0002.
CREATE TABLE audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  facility_id uuid,
  actor_user_id uuid REFERENCES users (id),
  action text NOT NULL,
  entity_type text NOT NULL,
  entity_id uuid,
  before jsonb,
  after jsonb,
  ip_address text,
  user_agent text,
  request_id text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT audit_logs_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id)
);
CREATE INDEX audit_logs_org_created_idx
  ON audit_logs (organization_id, created_at);
CREATE INDEX audit_logs_entity_idx ON audit_logs (entity_type, entity_id);

-- updated_at triggers for every table that has the column.
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations', 'facilities', 'departments', 'rooms', 'users',
    'organization_memberships', 'roles', 'patients', 'patient_contacts',
    'patient_identifiers', 'patient_allergies', 'practitioners',
    'practitioner_facilities', 'practitioner_availability',
    'appointments', 'queues', 'queue_entries', 'encounters',
    'observations', 'clinical_notes', 'prescriptions',
    'prescription_items', 'diagnostic_catalog_items',
    'diagnostic_orders', 'diagnostic_order_items',
    'diagnostic_results', 'invoices', 'invoice_items', 'payments',
    'refunds', 'documents', 'notifications'
  ]
  LOOP
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE UPDATE ON %I '
      'FOR EACH ROW EXECUTE FUNCTION set_updated_at()',
      t || '_set_updated_at', t
    );
  END LOOP;
END;
$$;
