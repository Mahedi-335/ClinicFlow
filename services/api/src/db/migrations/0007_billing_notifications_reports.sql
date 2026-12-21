-- ClinicFlow migration 0007: billing, notifications, reports, audit.
--
-- Money stays integer minor units with explicit currency; the server
-- calculates every invoice total. Payments and approved refunds are
-- append-only ledger entries: corrections are new entries
-- (adjustments / refunds), never edits. An invoice line that came
-- from an encounter consultation or a diagnostic order item carries
-- a unique source link so the same charge cannot be billed twice;
-- voiding an unpaid invoice releases its source links.
-- Notification delivery is adapter-based with attempt/failure logs
-- and per-patient channel opt-out. Report exports and data export
-- requests are tracked jobs, never silent downloads.

ALTER TYPE payment_method ADD VALUE IF NOT EXISTS 'other_local';
ALTER TYPE notification_status ADD VALUE IF NOT EXISTS 'delivered';
ALTER TYPE notification_status ADD VALUE IF NOT EXISTS 'suppressed';

-- Service catalog: consultation / procedure / diagnostic / other.
CREATE TABLE service_catalog_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  facility_id uuid,
  code text NOT NULL,
  name text NOT NULL,
  category text NOT NULL,
  price_minor bigint NOT NULL CHECK (price_minor >= 0),
  currency char(3) NOT NULL,
  tax_rate_bps integer NOT NULL DEFAULT 0
    CHECK (tax_rate_bps >= 0 AND tax_rate_bps <= 10000),
  diagnostic_catalog_item_id uuid,
  status text NOT NULL DEFAULT 'active',
  version integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT service_catalog_items_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT service_catalog_items_org_code_unique UNIQUE (organization_id, code),
  CONSTRAINT service_catalog_items_category_check
    CHECK (category IN ('consultation', 'procedure', 'diagnostic', 'other')),
  CONSTRAINT service_catalog_items_status_check
    CHECK (status IN ('active', 'inactive')),
  CONSTRAINT service_catalog_items_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id),
  CONSTRAINT service_catalog_items_diagnostic_fk
    FOREIGN KEY (organization_id, diagnostic_catalog_item_id)
    REFERENCES diagnostic_catalog_items (organization_id, id)
);
CREATE INDEX service_catalog_items_org_status_idx
  ON service_catalog_items (organization_id, status, category);

-- Invoice numbers are allocated atomically per organization at issue.
CREATE TABLE invoice_number_sequences (
  organization_id uuid NOT NULL REFERENCES organizations (id),
  next_value bigint NOT NULL DEFAULT 1 CHECK (next_value >= 1),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (organization_id)
);

-- Draft invoices have no number until issued.
ALTER TABLE invoices ALTER COLUMN invoice_number DROP NOT NULL;
ALTER TABLE invoices ADD COLUMN appointment_id uuid;
ALTER TABLE invoices ADD COLUMN practitioner_id uuid;
ALTER TABLE invoices ADD COLUMN adjustment_minor bigint NOT NULL DEFAULT 0;
ALTER TABLE invoices ADD COLUMN void_reason text;
ALTER TABLE invoices ADD COLUMN voided_at timestamptz;
ALTER TABLE invoices ADD COLUMN voided_by_user_id uuid REFERENCES users (id);
ALTER TABLE invoices ADD COLUMN created_by_user_id uuid REFERENCES users (id);
ALTER TABLE invoices
  ADD CONSTRAINT invoices_appointment_fk
  FOREIGN KEY (organization_id, appointment_id)
  REFERENCES appointments (organization_id, id);
ALTER TABLE invoices
  ADD CONSTRAINT invoices_practitioner_fk
  FOREIGN KEY (organization_id, practitioner_id)
  REFERENCES practitioners (organization_id, id);
CREATE INDEX invoices_org_status_idx
  ON invoices (organization_id, status, created_at DESC);
CREATE INDEX invoices_facility_issued_idx
  ON invoices (organization_id, facility_id, issued_at DESC);

-- Line-level discount/tax and double-billing source links.
ALTER TABLE invoice_items ADD COLUMN service_catalog_item_id uuid;
ALTER TABLE invoice_items ADD COLUMN category text NOT NULL DEFAULT 'other';
ALTER TABLE invoice_items ADD COLUMN discount_minor bigint NOT NULL DEFAULT 0
  CHECK (discount_minor >= 0);
ALTER TABLE invoice_items ADD COLUMN tax_rate_bps integer NOT NULL DEFAULT 0
  CHECK (tax_rate_bps >= 0 AND tax_rate_bps <= 10000);
ALTER TABLE invoice_items ADD COLUMN tax_minor bigint NOT NULL DEFAULT 0
  CHECK (tax_minor >= 0);
ALTER TABLE invoice_items ADD COLUMN source_type text;
ALTER TABLE invoice_items ADD COLUMN source_id uuid;
ALTER TABLE invoice_items ADD COLUMN sort_order integer NOT NULL DEFAULT 0;
ALTER TABLE invoice_items
  ADD CONSTRAINT invoice_items_service_fk
  FOREIGN KEY (organization_id, service_catalog_item_id)
  REFERENCES service_catalog_items (organization_id, id);
ALTER TABLE invoice_items
  ADD CONSTRAINT invoice_items_category_check
  CHECK (category IN ('consultation', 'procedure', 'diagnostic', 'other'));
ALTER TABLE invoice_items
  ADD CONSTRAINT invoice_items_discount_check
  CHECK (discount_minor <= line_total_minor);
CREATE UNIQUE INDEX invoice_items_source_unique
  ON invoice_items (organization_id, source_type, source_id)
  WHERE source_id IS NOT NULL;

-- Post-issue corrections are adjustment entries; lines never change.
CREATE TABLE invoice_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  invoice_id uuid NOT NULL,
  kind text NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL,
  reason text NOT NULL,
  created_by_user_id uuid REFERENCES users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT invoice_adjustments_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT invoice_adjustments_kind_check
    CHECK (kind IN ('credit', 'debit', 'write_off')),
  CONSTRAINT invoice_adjustments_invoice_fk
    FOREIGN KEY (organization_id, invoice_id)
    REFERENCES invoices (organization_id, id)
);
CREATE INDEX invoice_adjustments_invoice_idx
  ON invoice_adjustments (invoice_id);

CREATE INDEX payments_org_received_idx
  ON payments (organization_id, received_at DESC);
CREATE INDEX payments_facility_received_idx
  ON payments (organization_id, facility_id, received_at DESC);

-- Refund workflow: requested -> approved/rejected by a different
-- user. Only an approved refund moves money (negative ledger entry
-- against the invoice balance); the row itself is never deleted.
ALTER TABLE refunds ALTER COLUMN payment_id DROP NOT NULL;
ALTER TABLE refunds ADD COLUMN facility_id uuid;
ALTER TABLE refunds ADD COLUMN status text NOT NULL DEFAULT 'requested';
ALTER TABLE refunds ADD COLUMN method payment_method NOT NULL DEFAULT 'cash';
ALTER TABLE refunds ADD COLUMN return_reference text;
ALTER TABLE refunds ADD COLUMN requested_by_user_id uuid REFERENCES users (id);
ALTER TABLE refunds ADD COLUMN requested_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE refunds ADD COLUMN decided_at timestamptz;
ALTER TABLE refunds ADD COLUMN decision_note text;
ALTER TABLE refunds ADD COLUMN idempotency_key text;
ALTER TABLE refunds
  ADD CONSTRAINT refunds_org_id_unique UNIQUE (organization_id, id);
ALTER TABLE refunds
  ADD CONSTRAINT refunds_status_check
  CHECK (status IN ('requested', 'approved', 'rejected'));
ALTER TABLE refunds
  ADD CONSTRAINT refunds_facility_fk
  FOREIGN KEY (organization_id, facility_id)
  REFERENCES facilities (organization_id, id);
CREATE UNIQUE INDEX refunds_idempotency_unique
  ON refunds (organization_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;
CREATE INDEX refunds_invoice_status_idx
  ON refunds (organization_id, invoice_id, status);

-- Notification delivery tracking, retry schedule and opt-out.
ALTER TABLE notifications ADD COLUMN attempt_count integer NOT NULL DEFAULT 0
  CHECK (attempt_count >= 0);
ALTER TABLE notifications ADD COLUMN max_attempts integer NOT NULL DEFAULT 5
  CHECK (max_attempts > 0);
ALTER TABLE notifications ADD COLUMN next_attempt_at timestamptz;
ALTER TABLE notifications ADD COLUMN last_attempt_at timestamptz;
ALTER TABLE notifications ADD COLUMN delivered_at timestamptz;
ALTER TABLE notifications ADD COLUMN failure_reason text;
ALTER TABLE notifications ADD COLUMN recipient_address text;
ALTER TABLE notifications ADD COLUMN critical boolean NOT NULL DEFAULT false;
ALTER TABLE notifications
  ADD CONSTRAINT notifications_org_id_unique UNIQUE (organization_id, id);
CREATE INDEX notifications_due_idx
  ON notifications (organization_id, status, scheduled_at, next_attempt_at);

CREATE TABLE notification_attempts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  notification_id uuid NOT NULL,
  attempt_number integer NOT NULL CHECK (attempt_number > 0),
  status text NOT NULL,
  provider text NOT NULL,
  error text,
  attempted_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT notification_attempts_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT notification_attempts_status_check
    CHECK (status IN ('sent', 'delivered', 'failed', 'suppressed')),
  CONSTRAINT notification_attempts_notification_fk
    FOREIGN KEY (organization_id, notification_id)
    REFERENCES notifications (organization_id, id)
);
CREATE INDEX notification_attempts_notification_idx
  ON notification_attempts (notification_id, attempt_number);

CREATE TABLE patient_notification_preferences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  patient_id uuid NOT NULL,
  channel notification_channel NOT NULL,
  opted_out boolean NOT NULL DEFAULT false,
  updated_by_user_id uuid REFERENCES users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT patient_notification_preferences_org_id_unique
    UNIQUE (organization_id, id),
  CONSTRAINT patient_notification_preferences_unique
    UNIQUE (organization_id, patient_id, channel),
  CONSTRAINT patient_notification_preferences_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);

-- Async report export jobs: pending -> processing -> completed/failed.
CREATE TABLE report_export_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  facility_id uuid,
  requested_by_user_id uuid REFERENCES users (id),
  report_type text NOT NULL,
  format text NOT NULL DEFAULT 'csv',
  params jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL DEFAULT 'pending',
  result_content text,
  result_size_bytes bigint CHECK (result_size_bytes IS NULL OR result_size_bytes >= 0),
  row_count integer CHECK (row_count IS NULL OR row_count >= 0),
  error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  started_at timestamptz,
  completed_at timestamptz,
  CONSTRAINT report_export_jobs_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT report_export_jobs_type_check
    CHECK (report_type IN ('revenue', 'no_show', 'workload', 'queue_wait', 'audit')),
  CONSTRAINT report_export_jobs_format_check CHECK (format IN ('csv', 'json')),
  CONSTRAINT report_export_jobs_status_check
    CHECK (status IN ('pending', 'processing', 'completed', 'failed')),
  CONSTRAINT report_export_jobs_facility_fk
    FOREIGN KEY (organization_id, facility_id)
    REFERENCES facilities (organization_id, id)
);
CREATE INDEX report_export_jobs_org_status_idx
  ON report_export_jobs (organization_id, status, created_at DESC);

-- Data export requests need owner/admin approval before any bundle
-- is generated; the bundle is stored on the request, audited.
CREATE TABLE data_export_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  patient_id uuid,
  scope text NOT NULL,
  status text NOT NULL DEFAULT 'requested',
  reason text,
  requested_by_user_id uuid REFERENCES users (id),
  decided_by_user_id uuid REFERENCES users (id),
  decided_at timestamptz,
  decision_note text,
  bundle jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT data_export_requests_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT data_export_requests_scope_check
    CHECK (scope IN ('patient', 'organization')),
  CONSTRAINT data_export_requests_status_check
    CHECK (status IN ('requested', 'approved', 'ready', 'rejected')),
  CONSTRAINT data_export_requests_patient_fk
    FOREIGN KEY (organization_id, patient_id)
    REFERENCES patients (organization_id, id)
);
CREATE INDEX data_export_requests_org_status_idx
  ON data_export_requests (organization_id, status, created_at DESC);

CREATE INDEX audit_logs_actor_idx
  ON audit_logs (organization_id, actor_user_id, created_at DESC);
CREATE INDEX audit_logs_action_idx
  ON audit_logs (organization_id, action, created_at DESC);

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'service_catalog_items', 'patient_notification_preferences',
    'data_export_requests'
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

ALTER TABLE service_catalog_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE service_catalog_items FORCE ROW LEVEL SECURITY;
CREATE POLICY service_catalog_items_tenant_isolation
  ON service_catalog_items
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

ALTER TABLE invoice_number_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoice_number_sequences FORCE ROW LEVEL SECURITY;
CREATE POLICY invoice_number_sequences_tenant_isolation
  ON invoice_number_sequences
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

ALTER TABLE invoice_adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoice_adjustments FORCE ROW LEVEL SECURITY;
CREATE POLICY invoice_adjustments_tenant_isolation
  ON invoice_adjustments
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

ALTER TABLE notification_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_attempts FORCE ROW LEVEL SECURITY;
CREATE POLICY notification_attempts_tenant_isolation
  ON notification_attempts
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

ALTER TABLE patient_notification_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE patient_notification_preferences FORCE ROW LEVEL SECURITY;
CREATE POLICY patient_notification_preferences_tenant_isolation
  ON patient_notification_preferences
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

ALTER TABLE report_export_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE report_export_jobs FORCE ROW LEVEL SECURITY;
CREATE POLICY report_export_jobs_tenant_isolation
  ON report_export_jobs
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

ALTER TABLE data_export_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE data_export_requests FORCE ROW LEVEL SECURITY;
CREATE POLICY data_export_requests_tenant_isolation
  ON data_export_requests
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinicflow_app') THEN
    EXECUTE 'GRANT SELECT, INSERT, UPDATE, DELETE ON service_catalog_items, '
      || 'invoice_number_sequences, invoice_adjustments, notification_attempts, '
      || 'patient_notification_preferences, report_export_jobs, '
      || 'data_export_requests TO clinicflow_app';
    -- Ledger entries are append-only for the app role.
    EXECUTE 'REVOKE UPDATE, DELETE ON payments FROM clinicflow_app';
    EXECUTE 'REVOKE DELETE ON refunds FROM clinicflow_app';
    EXECUTE 'REVOKE UPDATE, DELETE ON invoice_adjustments FROM clinicflow_app';
    EXECUTE 'REVOKE UPDATE, DELETE ON notification_attempts FROM clinicflow_app';
  END IF;
END;
$$;
