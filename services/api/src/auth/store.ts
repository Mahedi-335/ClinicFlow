import type { FacilityType, Permission, Role } from "@clinicflow/shared";

/**
 * Storage boundary for auth/organization features.
 *
 * Two implementations:
 * - PgAuthStore: PostgreSQL, tenant transactions set
 *   app.organization_id so RLS scopes every tenant query.
 * - MemoryAuthStore: in-memory, for unit tests without a database.
 *
 * Services never build SQL and never trust a client-supplied
 * organization id: the organization always comes from registration,
 * the login slug resolution, a stored token, or the authenticated
 * membership.
 */

export interface OrganizationRecord {
  id: string;
  name: string;
  slug: string;
  timezone: string;
  defaultCurrency: string;
  defaultLocale: string;
  status: string;
}

export interface UserRecord {
  id: string;
  email: string;
  passwordHash: string | null;
  displayName: string;
  phone: string | null;
  mfaEnabled: boolean;
  status: string;
  lastLoginAt: Date | null;
}

export interface MembershipRecord {
  id: string;
  organizationId: string;
  userId: string;
  status: "invited" | "active" | "suspended" | "revoked";
  joinedAt: Date | null;
}

export interface RoleAssignment {
  role: Role;
  facilityId: string | null;
}

export interface MembershipRoleRecord extends RoleAssignment {
  permissions: Permission[];
}

export interface SessionRecord {
  id: string;
  userId: string;
  organizationId: string;
  membershipId: string;
  familyId: string;
  refreshTokenHash: string;
  status: "active" | "rotated" | "revoked" | "expired";
  expiresAt: Date;
  revokedAt: Date | null;
  replacedById: string | null;
}

export type AuthTokenPurpose = "password_reset" | "invitation" | "mfa_challenge";

export interface AuthTokenRecord {
  id: string;
  purpose: AuthTokenPurpose;
  userId: string | null;
  organizationId: string | null;
  membershipId: string | null;
  tokenHash: string;
  payload: Record<string, unknown>;
  expiresAt: Date;
  consumedAt: Date | null;
}

export interface MfaRecord {
  userId: string;
  secretEncrypted: string;
  enabled: boolean;
  recoveryCodeHashes: string[];
  confirmedAt: Date | null;
}

export interface FacilityRecord {
  id: string;
  organizationId: string;
  name: string;
  code: string;
  type: FacilityType;
  addressLine: string | null;
  city: string | null;
  countryCode: string;
  phone: string | null;
  timezone: string;
  status: string;
}

export interface DepartmentRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  name: string;
  code: string;
}

export interface RoomRecord {
  id: string;
  organizationId: string;
  facilityId: string;
  departmentId: string | null;
  name: string;
  code: string;
}

export interface AuditEvent {
  organizationId: string;
  facilityId?: string | null;
  actorUserId?: string | null;
  action: string;
  entityType: string;
  entityId?: string | null;
  after?: Record<string, unknown> | null;
  ipAddress?: string | null;
  userAgent?: string | null;
}

export interface AuthStore {
  /** Run work in one transaction with RLS tenant context applied. */
  withTenant<T>(organizationId: string, work: (tx: AuthStore) => Promise<T>): Promise<T>;
  /** Run work in one transaction without tenant context (auth bootstrap). */
  withoutTenant<T>(work: (tx: AuthStore) => Promise<T>): Promise<T>;

  findOrganizationBySlug(slug: string): Promise<OrganizationRecord | null>;
  findOrganizationById(id: string): Promise<OrganizationRecord | null>;
  createOrganization(org: OrganizationRecord): Promise<void>;
  updateOrganization(
    id: string,
    patch: Partial<Omit<OrganizationRecord, "id" | "slug">>,
  ): Promise<OrganizationRecord | null>;

  findUserByEmail(email: string): Promise<UserRecord | null>;
  findUserById(id: string): Promise<UserRecord | null>;
  createUser(user: UserRecord): Promise<void>;
  updateUser(id: string, patch: Partial<UserRecord>): Promise<void>;

  createMembership(membership: MembershipRecord): Promise<void>;
  findMembership(organizationId: string, userId: string): Promise<MembershipRecord | null>;
  findMembershipById(
    organizationId: string,
    membershipId: string,
  ): Promise<MembershipRecord | null>;
  listMemberships(organizationId: string): Promise<MembershipRecord[]>;
  updateMembership(
    organizationId: string,
    membershipId: string,
    patch: Partial<MembershipRecord>,
  ): Promise<void>;

  listSystemRoles(): Promise<Array<{ role: Role; permissions: Permission[] }>>;
  replaceMembershipRoles(
    organizationId: string,
    membershipId: string,
    assignments: RoleAssignment[],
  ): Promise<void>;
  getMembershipRoles(organizationId: string, membershipId: string): Promise<MembershipRoleRecord[]>;

  createSession(session: SessionRecord): Promise<void>;
  findSessionById(id: string): Promise<SessionRecord | null>;
  findSessionByRefreshHash(hash: string): Promise<SessionRecord | null>;
  updateSession(id: string, patch: Partial<SessionRecord>): Promise<void>;
  revokeSessionFamily(familyId: string): Promise<void>;
  revokeUserSessions(userId: string, organizationId?: string): Promise<void>;

  createAuthToken(token: AuthTokenRecord): Promise<void>;
  findAuthTokenByHash(hash: string): Promise<AuthTokenRecord | null>;
  consumeAuthToken(id: string): Promise<void>;
  invalidateAuthTokens(userId: string, purpose: AuthTokenPurpose): Promise<void>;

  findMfa(userId: string): Promise<MfaRecord | null>;
  upsertMfa(record: MfaRecord): Promise<void>;
  deleteMfa(userId: string): Promise<void>;

  createFacility(facility: FacilityRecord): Promise<void>;
  listFacilities(organizationId: string): Promise<FacilityRecord[]>;
  findFacility(organizationId: string, id: string): Promise<FacilityRecord | null>;
  updateFacility(
    organizationId: string,
    id: string,
    patch: Partial<FacilityRecord>,
  ): Promise<FacilityRecord | null>;

  createDepartment(department: DepartmentRecord): Promise<void>;
  listDepartments(organizationId: string, facilityId?: string): Promise<DepartmentRecord[]>;
  updateDepartment(
    organizationId: string,
    id: string,
    patch: Partial<DepartmentRecord>,
  ): Promise<DepartmentRecord | null>;
  deleteDepartment(organizationId: string, id: string): Promise<boolean>;

  createRoom(room: RoomRecord): Promise<void>;
  listRooms(organizationId: string, facilityId?: string): Promise<RoomRecord[]>;
  updateRoom(
    organizationId: string,
    id: string,
    patch: Partial<RoomRecord>,
  ): Promise<RoomRecord | null>;
  deleteRoom(organizationId: string, id: string): Promise<boolean>;

  listModules(organizationId: string): Promise<Array<{ moduleCode: string; enabled: boolean }>>;
  setModule(organizationId: string, moduleCode: string, enabled: boolean): Promise<void>;

  audit(event: AuditEvent): Promise<void>;
  /** Test/inspection helper; Pg implementation reads audit_logs. */
  listAuditActions(organizationId: string): Promise<string[]>;
}

export const AUTH_STORE = "AUTH_STORE";
