-- ClinicFlow seed: system permissions and roles only.
-- No patient data, no users, no secrets. Idempotent: safe to re-run.
-- Run as the migrator role (BYPASSRLS) after migrations.

INSERT INTO permissions (code) VALUES
  ('organization.manage'),
  ('facility.manage'),
  ('users.manage'),
  ('roles.manage'),
  ('patients.read'),
  ('patients.create'),
  ('patients.update'),
  ('appointments.manage'),
  ('queue.manage'),
  ('encounters.read'),
  ('encounters.create'),
  ('encounters.finalize'),
  ('prescriptions.create'),
  ('prescriptions.sign'),
  ('diagnostics.order'),
  ('diagnostics.result.enter'),
  ('diagnostics.result.authorize'),
  ('billing.create'),
  ('payments.record'),
  ('refunds.approve'),
  ('reports.read'),
  ('audit.read'),
  ('exports.manage')
ON CONFLICT (code) DO NOTHING;

INSERT INTO roles (code, name, is_system) VALUES
  ('organization_owner', 'Organization Owner', true),
  ('clinic_administrator', 'Clinic Administrator', true),
  ('medical_director', 'Medical Director', true),
  ('doctor', 'Doctor', true),
  ('nurse', 'Nurse', true),
  ('receptionist', 'Receptionist', true),
  ('billing_officer', 'Billing Officer', true),
  ('diagnostic_technician', 'Diagnostic Technician', true),
  ('lab_reviewer', 'Lab Reviewer', true),
  ('auditor', 'Auditor', true),
  ('patient', 'Patient', true)
ON CONFLICT (code) WHERE organization_id IS NULL DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'organization.manage','facility.manage','users.manage','roles.manage','patients.read','patients.create','patients.update','appointments.manage','queue.manage','encounters.read','encounters.create','encounters.finalize','prescriptions.create','prescriptions.sign','diagnostics.order','diagnostics.result.enter','diagnostics.result.authorize','billing.create','payments.record','refunds.approve','reports.read','audit.read','exports.manage'
)
WHERE r.code = 'organization_owner' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'facility.manage','users.manage','roles.manage','patients.read','appointments.manage','queue.manage','reports.read','exports.manage'
)
WHERE r.code = 'clinic_administrator' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'patients.read','encounters.read','encounters.create','encounters.finalize','prescriptions.create','prescriptions.sign','diagnostics.order','diagnostics.result.authorize','reports.read','audit.read'
)
WHERE r.code = 'medical_director' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'patients.read','appointments.manage','queue.manage','encounters.read','encounters.create','encounters.finalize','prescriptions.create','prescriptions.sign','diagnostics.order'
)
WHERE r.code = 'doctor' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'patients.read','queue.manage','encounters.read','encounters.create'
)
WHERE r.code = 'nurse' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'patients.read','patients.create','patients.update','appointments.manage','queue.manage'
)
WHERE r.code = 'receptionist' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'patients.read','billing.create','payments.record','reports.read'
)
WHERE r.code = 'billing_officer' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'diagnostics.result.enter'
)
WHERE r.code = 'diagnostic_technician' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'diagnostics.result.authorize','reports.read'
)
WHERE r.code = 'lab_reviewer' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.code IN (
'audit.read','reports.read'
)
WHERE r.code = 'auditor' AND r.organization_id IS NULL
ON CONFLICT (role_id, permission_id) DO NOTHING;

