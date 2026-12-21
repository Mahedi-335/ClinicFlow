-- ClinicFlow migration 0004: patients, practitioners, scheduling setup.
--
-- Adds patient conditions/medical history, per-organization patient
-- number sequences, practitioner credentials, room assignment,
-- leave/holiday/exceptions, capacity rules, and search indexes.
-- Every new table is a tenant table: organization_id, composite
-- foreign keys, RLS enabled+forced with the standard policy.

CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Sequential patient numbers per organization (P-000001, ...).
-- Allocated with an atomic upsert inside the registration
-- transaction; the unique constraint on patients stays the backstop.
CREATE TABLE patient_number_sequences (
  organization_id uuid PRIMARY KEY REFERENCES organizations (id),
  next_value bigint NOT NULL DEFAULT 1 CHECK (next_value >= 1),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
-- Seed from any pre-existing P-<number> patient numbers.
INSERT INTO patient_number_sequences (organization_id, next_value)
SELECT organization_id,
       COALESCE(MAX(NULLIF(regexp_replace(patient_number, '^P-0*', ''), '')::bigint), 0) + 1
FROM patients
WHERE patient_number ~ '^P-[0-9]+$'
GROUP BY organization_id
ON CONFLICT (organization_id) DO NOTHING;

CREATE TABLE patient_conditions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  name text NOT NULL,
  code text,
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'resolved', 'chronic', 'suspected')),
  diagnosed_on date,
  notes text,
  recorded_by_user_id uuid REFERENCES users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT patient_conditions_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);
CREATE INDEX patient_conditions_patient_idx
  ON patient_conditions (organization_id, patient_id);

CREATE TABLE patient_medical_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  category text NOT NULL
    CHECK (category IN ('surgery', 'hospitalization', 'family', 'social', 'medication', 'other')),
  title text NOT NULL,
  description text,
  occurred_on date,
  recorded_by_user_id uuid REFERENCES users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT patient_medical_history_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);
CREATE INDEX patient_medical_history_patient_idx
  ON patient_medical_history (organization_id, patient_id);

CREATE TABLE practitioner_credentials (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  credential_type text NOT NULL
    CHECK (credential_type IN ('medical_registration', 'degree', 'specialist', 'license', 'other')),
  credential_number text NOT NULL,
  issuing_authority text,
  issued_on date,
  expires_on date,
  verified boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT practitioner_credentials_unique
    UNIQUE (organization_id, practitioner_id, credential_type, credential_number),
  CONSTRAINT practitioner_credentials_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id)
);
CREATE INDEX practitioner_credentials_practitioner_idx
  ON practitioner_credentials (organization_id, practitioner_id);

-- Room-level assignment (Phase 2 had facility + department).
ALTER TABLE practitioner_facilities ADD COLUMN room_id uuid;
ALTER TABLE practitioner_facilities
  ADD CONSTRAINT practitioner_facilities_room_fk
  FOREIGN KEY (organization_id, room_id)
  REFERENCES rooms (organization_id, id);

CREATE TABLE practitioner_exceptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  facility_id uuid,
  kind text NOT NULL
    CHECK (kind IN ('leave', 'holiday', 'exception', 'extra_session')),
  starts_on date NOT NULL,
  ends_on date NOT NULL,
  starts_at time,
  ends_at time,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT practitioner_exceptions_range_check CHECK (ends_on >= starts_on),
  CONSTRAINT practitioner_exceptions_time_check CHECK (
    (starts_at IS NULL) = (ends_at IS NULL)
    AND (starts_at IS NULL OR ends_at > starts_at)
  ),
  CONSTRAINT practitioner_exceptions_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id),
  CONSTRAINT practitioner_exceptions_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id)
);
CREATE INDEX practitioner_exceptions_lookup_idx
  ON practitioner_exceptions (organization_id, practitioner_id, starts_on, ends_on);

CREATE TABLE practitioner_capacity_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  practitioner_id uuid NOT NULL,
  facility_id uuid,
  max_per_session integer CHECK (max_per_session IS NULL OR max_per_session > 0),
  max_per_day integer CHECK (max_per_day IS NULL OR max_per_day > 0),
  effective_from date,
  effective_to date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT practitioner_capacity_rules_practitioner_fk
    FOREIGN KEY (organization_id, practitioner_id)
    REFERENCES practitioners (organization_id, id),
  CONSTRAINT practitioner_capacity_rules_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id)
);
CREATE UNIQUE INDEX practitioner_capacity_rules_unique
  ON practitioner_capacity_rules (
    organization_id,
    practitioner_id,
    COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid)
  )
  WHERE deleted_at IS NULL;

-- Indexed patient/practitioner search: trigram for name fragments,
-- btree for phone / patient number / identifier exact-prefix lookup.
CREATE INDEX patients_name_trgm_idx
  ON patients USING gin (lower(full_name) gin_trgm_ops);
CREATE INDEX patients_org_dob_idx ON patients (organization_id, date_of_birth);
CREATE INDEX patient_identifiers_value_idx
  ON patient_identifiers (organization_id, identifier_value);
CREATE INDEX patient_contacts_value_idx
  ON patient_contacts (organization_id, value);
CREATE INDEX practitioners_name_trgm_idx
  ON practitioners USING gin (lower(full_name) gin_trgm_ops);
CREATE INDEX documents_patient_created_idx
  ON documents (organization_id, patient_id, created_at DESC);

ALTER TABLE patient_number_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE patient_number_sequences FORCE ROW LEVEL SECURITY;
ALTER TABLE patient_conditions ENABLE ROW LEVEL SECURITY;
ALTER TABLE patient_conditions FORCE ROW LEVEL SECURITY;
ALTER TABLE patient_medical_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE patient_medical_history FORCE ROW LEVEL SECURITY;
ALTER TABLE practitioner_credentials ENABLE ROW LEVEL SECURITY;
ALTER TABLE practitioner_credentials FORCE ROW LEVEL SECURITY;
ALTER TABLE practitioner_exceptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE practitioner_exceptions FORCE ROW LEVEL SECURITY;
ALTER TABLE practitioner_capacity_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE practitioner_capacity_rules FORCE ROW LEVEL SECURITY;

CREATE POLICY patient_number_sequences_tenant_isolation ON patient_number_sequences
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());
CREATE POLICY patient_conditions_tenant_isolation ON patient_conditions
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());
CREATE POLICY patient_medical_history_tenant_isolation ON patient_medical_history
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());
CREATE POLICY practitioner_credentials_tenant_isolation ON practitioner_credentials
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());
CREATE POLICY practitioner_exceptions_tenant_isolation ON practitioner_exceptions
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());
CREATE POLICY practitioner_capacity_rules_tenant_isolation ON practitioner_capacity_rules
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinicflow_app') THEN
    EXECUTE 'GRANT SELECT, INSERT, UPDATE, DELETE ON patient_number_sequences, patient_conditions, patient_medical_history, practitioner_credentials, practitioner_exceptions, practitioner_capacity_rules TO clinicflow_app';
  END IF;
END;
$$;
