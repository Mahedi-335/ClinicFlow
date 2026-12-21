/**
 * ClinicFlow permission codes, frozen in Phase 0 from the PRD.
 * The backend checks these on every protected route; the app only
 * uses them to filter navigation and actions.
 */
export const PERMISSIONS = [
  "organization.manage",
  "facility.manage",
  "users.manage",
  "roles.manage",
  "patients.read",
  "patients.create",
  "patients.update",
  "appointments.manage",
  "queue.manage",
  "encounters.read",
  "encounters.create",
  "encounters.finalize",
  "prescriptions.create",
  "prescriptions.sign",
  "diagnostics.order",
  "diagnostics.result.enter",
  "diagnostics.result.authorize",
  "billing.create",
  "payments.record",
  "refunds.approve",
  "reports.read",
  "audit.read",
  "exports.manage",
] as const;

export type Permission = (typeof PERMISSIONS)[number];

export const ROLES = [
  "organization_owner",
  "clinic_administrator",
  "medical_director",
  "doctor",
  "nurse",
  "receptionist",
  "billing_officer",
  "diagnostic_technician",
  "lab_reviewer",
  "auditor",
  "patient",
] as const;

export type Role = (typeof ROLES)[number];

/**
 * Roles staff management may grant. `organization_owner` is created
 * only by organization registration (never handed out by invite or
 * role assignment, so a clinic administrator cannot mint an owner),
 * and `patient` is not a staff role at all. Mirrors the mobile app's
 * staffAssignableRoles list; the API enforces it again server-side.
 */
export const STAFF_ASSIGNABLE_ROLES = [
  "clinic_administrator",
  "medical_director",
  "doctor",
  "nurse",
  "receptionist",
  "billing_officer",
  "diagnostic_technician",
  "lab_reviewer",
  "auditor",
] as const;

export type StaffAssignableRole = (typeof STAFF_ASSIGNABLE_ROLES)[number];

/** Default permission set per role. Clinics may customise roles later;
 *  sensitive separations (e.g. receptionist vs clinical history) stay. */
export const ROLE_PERMISSIONS: Record<Role, readonly Permission[]> = {
  organization_owner: PERMISSIONS,
  clinic_administrator: [
    "facility.manage",
    "users.manage",
    "roles.manage",
    "patients.read",
    "appointments.manage",
    "queue.manage",
    // Refund decisions sit with administration (and the owner):
    // the billing officer requests, a different approver decides.
    "refunds.approve",
    "reports.read",
    "exports.manage",
  ],
  medical_director: [
    "patients.read",
    "encounters.read",
    "encounters.create",
    "encounters.finalize",
    "prescriptions.create",
    "prescriptions.sign",
    "diagnostics.order",
    "diagnostics.result.authorize",
    "reports.read",
    "audit.read",
  ],
  doctor: [
    "patients.read",
    "appointments.manage",
    "queue.manage",
    "encounters.read",
    "encounters.create",
    "encounters.finalize",
    "prescriptions.create",
    "prescriptions.sign",
    "diagnostics.order",
  ],
  nurse: ["patients.read", "queue.manage", "encounters.read", "encounters.create"],
  receptionist: [
    "patients.read",
    "patients.create",
    "patients.update",
    "appointments.manage",
    "queue.manage",
  ],
  billing_officer: ["patients.read", "billing.create", "payments.record", "reports.read"],
  diagnostic_technician: ["diagnostics.result.enter"],
  lab_reviewer: ["diagnostics.result.authorize", "reports.read"],
  auditor: ["audit.read", "reports.read"],
  patient: [],
};

export function hasPermission(role: Role, permission: Permission): boolean {
  return ROLE_PERMISSIONS[role].includes(permission);
}
