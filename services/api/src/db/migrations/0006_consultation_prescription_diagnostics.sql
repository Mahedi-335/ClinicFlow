-- ClinicFlow migration 0006: consultation, prescription, diagnostics.
--
-- Signed clinical records are never overwritten. Clinical notes,
-- prescriptions and authorized diagnostic results amend by inserting
-- a new version row that supersedes the original; the original stays
-- readable for audit. Prescription numbers are allocated atomically
-- per organization at signing time, like patient numbers.
-- The system records only what authorized humans enter: no
-- autonomous diagnosis, treatment or prescription approval.

ALTER TYPE encounter_status ADD VALUE IF NOT EXISTS 'completed';

-- Encounter lifecycle: in_progress -> completed / cancelled.
ALTER TABLE encounters ADD COLUMN queue_entry_id uuid;
ALTER TABLE encounters ADD COLUMN completed_at timestamptz;
ALTER TABLE encounters ADD COLUMN cancelled_at timestamptz;
ALTER TABLE encounters ADD COLUMN cancel_reason text;
ALTER TABLE encounters ADD COLUMN created_by_user_id uuid REFERENCES users (id);
ALTER TABLE encounters
  ADD CONSTRAINT encounters_queue_entry_fk
  FOREIGN KEY (organization_id, queue_entry_id)
  REFERENCES queue_entries (organization_id, id);
-- One active encounter per appointment, enforced in the database.
CREATE UNIQUE INDEX encounters_active_appointment_unique
  ON encounters (organization_id, appointment_id)
  WHERE appointment_id IS NOT NULL AND status = 'in_progress' AND deleted_at IS NULL;
CREATE INDEX encounters_practitioner_idx
  ON encounters (organization_id, practitioner_id, started_at DESC);
CREATE INDEX encounters_org_status_idx
  ON encounters (organization_id, status, started_at DESC);

-- Vitals are stored as one observation row per sign, grouped by set.
ALTER TABLE observations ADD COLUMN observation_set_id uuid;
CREATE INDEX observations_set_idx ON observations (observation_set_id);

-- Note amendment trail: who signed, why a version was amended.
ALTER TABLE clinical_notes ADD COLUMN signed_by_user_id uuid REFERENCES users (id);
ALTER TABLE clinical_notes ADD COLUMN amendment_reason text;
-- One draft note per encounter at a time.
CREATE UNIQUE INDEX clinical_notes_draft_encounter_unique
  ON clinical_notes (organization_id, encounter_id)
  WHERE status = 'draft';

-- Prescription numbering, versioning and amendment trail.
ALTER TABLE prescriptions ADD COLUMN prescription_number text;
ALTER TABLE prescriptions ADD COLUMN prescription_version integer NOT NULL DEFAULT 1
  CHECK (prescription_version > 0);
ALTER TABLE prescriptions ADD COLUMN supersedes_id uuid;
ALTER TABLE prescriptions ADD COLUMN amendment_reason text;
ALTER TABLE prescriptions ADD COLUMN allergy_warning_confirmed boolean NOT NULL DEFAULT false;
ALTER TABLE prescriptions ADD COLUMN created_by_user_id uuid REFERENCES users (id);
ALTER TABLE prescriptions
  ADD CONSTRAINT prescriptions_supersedes_fk
  FOREIGN KEY (organization_id, supersedes_id)
  REFERENCES prescriptions (organization_id, id);
CREATE UNIQUE INDEX prescriptions_org_number_version_unique
  ON prescriptions (organization_id, prescription_number, prescription_version)
  WHERE prescription_number IS NOT NULL;

CREATE TABLE prescription_number_sequences (
  organization_id uuid NOT NULL REFERENCES organizations (id),
  next_value bigint NOT NULL DEFAULT 1 CHECK (next_value >= 1),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (organization_id)
);

-- Structured medication items: dose, route, frequency, food timing.
ALTER TABLE prescription_items ADD COLUMN route text NOT NULL DEFAULT 'oral';
ALTER TABLE prescription_items ADD COLUMN frequency_code text;
ALTER TABLE prescription_items ADD COLUMN frequency_text text;
ALTER TABLE prescription_items ADD COLUMN food_timing text NOT NULL DEFAULT 'any_time';
ALTER TABLE prescription_items
  ADD CONSTRAINT prescription_items_route_check
  CHECK (route IN ('oral', 'topical', 'inhaled', 'injection_im', 'injection_iv',
                   'subcutaneous', 'drops_eye', 'drops_ear', 'drops_nasal',
                   'rectal', 'vaginal', 'other'));
ALTER TABLE prescription_items
  ADD CONSTRAINT prescription_items_food_timing_check
  CHECK (food_timing IN ('before_food', 'after_food', 'with_food',
                         'empty_stomach', 'any_time'));

-- Diagnostic catalog: specimen type + reference range for result entry.
ALTER TABLE diagnostic_catalog_items ADD COLUMN specimen_type text;
ALTER TABLE diagnostic_catalog_items ADD COLUMN reference_range text;

-- Order provenance and cancellation.
ALTER TABLE diagnostic_orders ADD COLUMN ordered_by_user_id uuid REFERENCES users (id);
ALTER TABLE diagnostic_orders ADD COLUMN cancel_reason text;
ALTER TABLE diagnostic_orders
  ADD CONSTRAINT diagnostic_orders_priority_check
  CHECK (priority IN ('routine', 'urgent', 'stat'));
CREATE INDEX diagnostic_orders_org_status_idx
  ON diagnostic_orders (organization_id, status, created_at DESC);

-- Specimen flow on each order item.
ALTER TABLE diagnostic_order_items ADD COLUMN specimen_id text;
ALTER TABLE diagnostic_order_items ADD COLUMN collected_by_user_id uuid REFERENCES users (id);
ALTER TABLE diagnostic_order_items ADD COLUMN collected_at timestamptz;
ALTER TABLE diagnostic_order_items ADD COLUMN processing_at timestamptz;
ALTER TABLE diagnostic_order_items ADD COLUMN completed_at timestamptz;
ALTER TABLE diagnostic_order_items ADD COLUMN cancel_reason text;
ALTER TABLE diagnostic_order_items ADD COLUMN version integer NOT NULL DEFAULT 1;

-- Result entry is separate from authorization. result_status tracks
-- entered -> authorized; an amended result supersedes the original.
ALTER TABLE diagnostic_results ADD COLUMN result_status text NOT NULL DEFAULT 'entered';
ALTER TABLE diagnostic_results ADD COLUMN numeric_value text;
ALTER TABLE diagnostic_results ADD COLUMN flag text NOT NULL DEFAULT 'normal';
ALTER TABLE diagnostic_results ADD COLUMN entered_at timestamptz;
ALTER TABLE diagnostic_results ADD COLUMN supersedes_id uuid;
ALTER TABLE diagnostic_results ADD COLUMN amendment_reason text;
ALTER TABLE diagnostic_results ADD COLUMN result_version integer NOT NULL DEFAULT 1
  CHECK (result_version > 0);
ALTER TABLE diagnostic_results
  ADD CONSTRAINT diagnostic_results_result_status_check
  CHECK (result_status IN ('entered', 'authorized', 'amended', 'superseded'));
ALTER TABLE diagnostic_results
  ADD CONSTRAINT diagnostic_results_flag_check
  CHECK (flag IN ('normal', 'high', 'low', 'critical'));
ALTER TABLE diagnostic_results
  ADD CONSTRAINT diagnostic_results_org_id_unique UNIQUE (organization_id, id);
ALTER TABLE diagnostic_results
  ADD CONSTRAINT diagnostic_results_supersedes_fk
  FOREIGN KEY (organization_id, supersedes_id)
  REFERENCES diagnostic_results (organization_id, id);
CREATE INDEX diagnostic_results_patient_idx
  ON diagnostic_results (organization_id, patient_id, created_at DESC);

ALTER TABLE prescription_number_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE prescription_number_sequences FORCE ROW LEVEL SECURITY;

CREATE POLICY prescription_number_sequences_tenant_isolation
  ON prescription_number_sequences
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinicflow_app') THEN
    EXECUTE 'GRANT SELECT, INSERT, UPDATE, DELETE ON prescription_number_sequences TO clinicflow_app';
  END IF;
END;
$$;
