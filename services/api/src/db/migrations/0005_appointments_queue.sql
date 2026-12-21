-- ClinicFlow migration 0005: appointments and live queue.
--
-- Adds appointment reason category/detail (detail is restricted),
-- priority, idempotent creation, status-history metadata (reschedule
-- old/new times), queue room + one-queue-per-practitioner-day,
-- atomic queue token sequences, recall/serving tracking, one active
-- queue entry per appointment, and scheduled appointment reminders
-- on the notifications table. New table is tenant-owned with RLS.

-- Reminders are scheduled first, sent by Phase 7 adapters.
ALTER TYPE notification_status ADD VALUE IF NOT EXISTS 'scheduled';
ALTER TYPE notification_status ADD VALUE IF NOT EXISTS 'cancelled';

ALTER TABLE appointments ADD COLUMN reason_category text NOT NULL DEFAULT 'consultation';
ALTER TABLE appointments ADD COLUMN reason_detail text;
ALTER TABLE appointments ADD COLUMN priority integer NOT NULL DEFAULT 0;
ALTER TABLE appointments ADD COLUMN idempotency_key text;
ALTER TABLE appointments
  ADD CONSTRAINT appointments_reason_category_check
  CHECK (reason_category IN
    ('consultation', 'follow_up', 'review', 'procedure', 'diagnostic', 'other'));
ALTER TABLE appointments
  ADD CONSTRAINT appointments_priority_check CHECK (priority >= 0 AND priority <= 10);
ALTER TABLE appointments
  ADD CONSTRAINT appointments_source_check
  CHECK (source IN ('booked', 'walk_in', 'phone', 'online_request', 'reception'));
-- Retry-safe creation: one appointment per organization + key.
CREATE UNIQUE INDEX appointments_idempotency_unique
  ON appointments (organization_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;
CREATE INDEX appointments_practitioner_starts_idx
  ON appointments (organization_id, practitioner_id, starts_at);
CREATE INDEX appointments_org_status_starts_idx
  ON appointments (organization_id, status, starts_at);

-- Reschedule/cancel details (old/new times, reason) ride in metadata;
-- the history table itself stays append-only.
ALTER TABLE appointment_status_history ADD COLUMN metadata jsonb;

-- One live queue per facility + practitioner + service date, and
-- the room shown on the privacy-safe waiting-room display.
ALTER TABLE queues ADD COLUMN room_id uuid;
ALTER TABLE queues
  ADD CONSTRAINT queues_room_fk
  FOREIGN KEY (organization_id, room_id)
  REFERENCES rooms (organization_id, id);
CREATE UNIQUE INDEX queues_practitioner_day_unique
  ON queues (organization_id, facility_id, practitioner_id, service_date)
  WHERE practitioner_id IS NOT NULL;
CREATE UNIQUE INDEX queues_department_day_unique
  ON queues (organization_id, facility_id, department_id, service_date)
  WHERE practitioner_id IS NULL AND department_id IS NOT NULL;

ALTER TABLE queue_entries ADD COLUMN recall_count integer NOT NULL DEFAULT 0;
ALTER TABLE queue_entries ADD COLUMN serving_at timestamptz;
ALTER TABLE queue_entries ADD COLUMN skipped_at timestamptz;
-- Duplicate check-in backstop: one active entry per appointment.
CREATE UNIQUE INDEX queue_entries_active_appointment_unique
  ON queue_entries (organization_id, appointment_id)
  WHERE appointment_id IS NOT NULL
    AND status IN ('waiting', 'called', 'serving', 'skipped');

-- Atomic token numbers per queue (1, 2, 3, ...), allocated with an
-- upsert inside the check-in transaction like patient numbers.
CREATE TABLE queue_token_sequences (
  organization_id uuid NOT NULL,
  queue_id uuid NOT NULL,
  next_value bigint NOT NULL DEFAULT 1 CHECK (next_value >= 1),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (organization_id, queue_id),
  CONSTRAINT queue_token_sequences_queue_fk
    FOREIGN KEY (organization_id, queue_id)
    REFERENCES queues (organization_id, id)
);
-- Seed from any pre-existing tokens so numbers never repeat.
INSERT INTO queue_token_sequences (organization_id, queue_id, next_value)
SELECT organization_id, queue_id, COALESCE(MAX(token_number), 0) + 1
FROM queue_entries
GROUP BY organization_id, queue_id
ON CONFLICT (organization_id, queue_id) DO NOTHING;

-- Appointment reminders: scheduled notification rows, deduped so a
-- retry/reschedule never double-schedules the same offset.
ALTER TABLE notifications ADD COLUMN appointment_id uuid;
ALTER TABLE notifications ADD COLUMN dedupe_key text;
ALTER TABLE notifications
  ADD CONSTRAINT notifications_appointment_fk
  FOREIGN KEY (organization_id, appointment_id)
  REFERENCES appointments (organization_id, id);
CREATE UNIQUE INDEX notifications_dedupe_unique
  ON notifications (organization_id, dedupe_key)
  WHERE dedupe_key IS NOT NULL;
CREATE INDEX notifications_appointment_idx
  ON notifications (organization_id, appointment_id);
CREATE INDEX notifications_scheduled_idx
  ON notifications (status, scheduled_at)
  WHERE scheduled_at IS NOT NULL;

ALTER TABLE queue_token_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE queue_token_sequences FORCE ROW LEVEL SECURITY;

CREATE POLICY queue_token_sequences_tenant_isolation ON queue_token_sequences
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinicflow_app') THEN
    EXECUTE 'GRANT SELECT, INSERT, UPDATE, DELETE ON queue_token_sequences TO clinicflow_app';
  END IF;
END;
$$;
