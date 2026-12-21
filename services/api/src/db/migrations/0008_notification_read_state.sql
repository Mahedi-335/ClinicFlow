-- ClinicFlow migration 0008: notification-centre read state.
--
-- read_at / read_by_user_id record when a staff member marked a
-- notification read in the centre (POST /notifications/:id/mark-read).
-- NULL read_at = unread. Delivery status is unchanged: read state is
-- about the centre list, not about sending.

ALTER TABLE notifications
  ADD COLUMN read_at timestamptz,
  ADD COLUMN read_by_user_id uuid REFERENCES users (id);

CREATE INDEX notifications_org_unread_idx
  ON notifications (organization_id, created_at DESC)
  WHERE read_at IS NULL;
