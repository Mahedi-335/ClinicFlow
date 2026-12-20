import { ROLE_PERMISSIONS, ROLES, type Permission, type Role } from "@clinicflow/shared";
import type {
  AuditEvent,
  AuthStore,
  AuthTokenPurpose,
  AuthTokenRecord,
  DepartmentRecord,
  FacilityRecord,
  MembershipRecord,
  MembershipRoleRecord,
  MfaRecord,
  OrganizationRecord,
  RoleAssignment,
  RoomRecord,
  SessionRecord,
  UserRecord,
} from "./store";

interface State {
  organizations: Map<string, OrganizationRecord>;
  users: Map<string, UserRecord>;
  memberships: Map<string, MembershipRecord>;
  membershipRoles: Map<string, RoleAssignment[]>;
  sessions: Map<string, SessionRecord>;
  authTokens: Map<string, AuthTokenRecord>;
  mfa: Map<string, MfaRecord>;
  facilities: Map<string, FacilityRecord>;
  departments: Map<string, DepartmentRecord>;
  rooms: Map<string, RoomRecord>;
  modules: Map<string, boolean>;
  audit: AuditEvent[];
}

function emptyState(): State {
  return {
    organizations: new Map(),
    users: new Map(),
    memberships: new Map(),
    membershipRoles: new Map(),
    sessions: new Map(),
    authTokens: new Map(),
    mfa: new Map(),
    facilities: new Map(),
    departments: new Map(),
    rooms: new Map(),
    modules: new Map(),
    audit: [],
  };
}

function cloneState(state: State): State {
  return structuredClone(state);
}

/**
 * In-memory AuthStore for unit tests. Transactions snapshot and roll
 * back on error. Role/permission seed mirrors the SQL seed from the
 * shared package, so guard behaviour matches production.
 */
export class MemoryAuthStore implements AuthStore {
  private state: State;

  constructor(state: State = emptyState()) {
    this.state = state;
  }

  async withTenant<T>(_organizationId: string, work: (tx: AuthStore) => Promise<T>): Promise<T> {
    return this.transaction(work);
  }

  async withoutTenant<T>(work: (tx: AuthStore) => Promise<T>): Promise<T> {
    return this.transaction(work);
  }

  private async transaction<T>(work: (tx: AuthStore) => Promise<T>): Promise<T> {
    const snapshot = cloneState(this.state);
    try {
      return await work(this);
    } catch (error) {
      this.state = snapshot;
      throw error;
    }
  }

  async findOrganizationBySlug(slug: string): Promise<OrganizationRecord | null> {
    return (
      [...this.state.organizations.values()].find((org) => org.slug === slug.toLowerCase()) ?? null
    );
  }

  async findOrganizationById(id: string): Promise<OrganizationRecord | null> {
    return this.state.organizations.get(id) ?? null;
  }

  async createOrganization(org: OrganizationRecord): Promise<void> {
    if (await this.findOrganizationBySlug(org.slug)) {
      throw new Error("organization slug already exists");
    }
    this.state.organizations.set(org.id, { ...org });
  }

  async updateOrganization(
    id: string,
    patch: Partial<Omit<OrganizationRecord, "id" | "slug">>,
  ): Promise<OrganizationRecord | null> {
    const org = this.state.organizations.get(id);
    if (!org) return null;
    Object.assign(org, patch);
    return { ...org };
  }

  async findUserByEmail(email: string): Promise<UserRecord | null> {
    return (
      [...this.state.users.values()].find((user) => user.email === email.toLowerCase()) ?? null
    );
  }

  async findUserById(id: string): Promise<UserRecord | null> {
    const user = this.state.users.get(id);
    return user ? { ...user } : null;
  }

  async createUser(user: UserRecord): Promise<void> {
    if (await this.findUserByEmail(user.email)) {
      throw new Error("email already exists");
    }
    this.state.users.set(user.id, { ...user });
  }

  async updateUser(id: string, patch: Partial<UserRecord>): Promise<void> {
    const user = this.state.users.get(id);
    if (user) Object.assign(user, patch);
  }

  async createMembership(membership: MembershipRecord): Promise<void> {
    this.state.memberships.set(membership.id, { ...membership });
  }

  async findMembership(organizationId: string, userId: string): Promise<MembershipRecord | null> {
    return (
      [...this.state.memberships.values()].find(
        (m) => m.organizationId === organizationId && m.userId === userId,
      ) ?? null
    );
  }

  async findMembershipById(
    organizationId: string,
    membershipId: string,
  ): Promise<MembershipRecord | null> {
    const membership = this.state.memberships.get(membershipId);
    return membership && membership.organizationId === organizationId ? { ...membership } : null;
  }

  async listMemberships(organizationId: string): Promise<MembershipRecord[]> {
    return [...this.state.memberships.values()]
      .filter((m) => m.organizationId === organizationId)
      .map((m) => ({ ...m }));
  }

  async updateMembership(
    organizationId: string,
    membershipId: string,
    patch: Partial<MembershipRecord>,
  ): Promise<void> {
    const membership = this.state.memberships.get(membershipId);
    if (membership && membership.organizationId === organizationId) {
      Object.assign(membership, patch);
    }
  }

  async listSystemRoles(): Promise<Array<{ role: Role; permissions: Permission[] }>> {
    return ROLES.map((role) => ({
      role,
      permissions: [...ROLE_PERMISSIONS[role]],
    }));
  }

  async replaceMembershipRoles(
    _organizationId: string,
    membershipId: string,
    assignments: RoleAssignment[],
  ): Promise<void> {
    this.state.membershipRoles.set(
      membershipId,
      assignments.map((a) => ({ ...a })),
    );
  }

  async getMembershipRoles(
    _organizationId: string,
    membershipId: string,
  ): Promise<MembershipRoleRecord[]> {
    return (this.state.membershipRoles.get(membershipId) ?? []).map((a) => ({
      ...a,
      permissions: [...ROLE_PERMISSIONS[a.role]],
    }));
  }

  async createSession(session: SessionRecord): Promise<void> {
    this.state.sessions.set(session.id, { ...session });
  }

  async findSessionById(id: string): Promise<SessionRecord | null> {
    const session = this.state.sessions.get(id);
    return session ? { ...session } : null;
  }

  async findSessionByRefreshHash(hash: string): Promise<SessionRecord | null> {
    const session = [...this.state.sessions.values()].find((s) => s.refreshTokenHash === hash);
    return session ? { ...session } : null;
  }

  async updateSession(id: string, patch: Partial<SessionRecord>): Promise<void> {
    const session = this.state.sessions.get(id);
    if (session) Object.assign(session, patch);
  }

  async revokeSessionFamily(familyId: string): Promise<void> {
    for (const session of this.state.sessions.values()) {
      if (session.familyId === familyId && session.status === "active") {
        session.status = "revoked";
        session.revokedAt = new Date();
      }
    }
  }

  async revokeUserSessions(userId: string, organizationId?: string): Promise<void> {
    for (const session of this.state.sessions.values()) {
      if (
        session.userId === userId &&
        session.status === "active" &&
        (!organizationId || session.organizationId === organizationId)
      ) {
        session.status = "revoked";
        session.revokedAt = new Date();
      }
    }
  }

  async createAuthToken(token: AuthTokenRecord): Promise<void> {
    this.state.authTokens.set(token.id, { ...token });
  }

  async findAuthTokenByHash(hash: string): Promise<AuthTokenRecord | null> {
    const token = [...this.state.authTokens.values()].find((t) => t.tokenHash === hash);
    return token ? { ...token } : null;
  }

  async consumeAuthToken(id: string): Promise<void> {
    const token = this.state.authTokens.get(id);
    if (token) token.consumedAt = new Date();
  }

  async invalidateAuthTokens(userId: string, purpose: AuthTokenPurpose): Promise<void> {
    for (const token of this.state.authTokens.values()) {
      if (token.userId === userId && token.purpose === purpose && !token.consumedAt) {
        token.consumedAt = new Date();
      }
    }
  }

  async findMfa(userId: string): Promise<MfaRecord | null> {
    const record = this.state.mfa.get(userId);
    return record ? { ...record, recoveryCodeHashes: [...record.recoveryCodeHashes] } : null;
  }

  async upsertMfa(record: MfaRecord): Promise<void> {
    this.state.mfa.set(record.userId, {
      ...record,
      recoveryCodeHashes: [...record.recoveryCodeHashes],
    });
  }

  async deleteMfa(userId: string): Promise<void> {
    this.state.mfa.delete(userId);
  }

  async createFacility(facility: FacilityRecord): Promise<void> {
    this.state.facilities.set(facility.id, { ...facility });
  }

  async listFacilities(organizationId: string): Promise<FacilityRecord[]> {
    return [...this.state.facilities.values()]
      .filter((f) => f.organizationId === organizationId)
      .map((f) => ({ ...f }));
  }

  async findFacility(organizationId: string, id: string): Promise<FacilityRecord | null> {
    const facility = this.state.facilities.get(id);
    return facility && facility.organizationId === organizationId ? { ...facility } : null;
  }

  async updateFacility(
    organizationId: string,
    id: string,
    patch: Partial<FacilityRecord>,
  ): Promise<FacilityRecord | null> {
    const facility = this.state.facilities.get(id);
    if (!facility || facility.organizationId !== organizationId) return null;
    Object.assign(facility, patch);
    return { ...facility };
  }

  async createDepartment(department: DepartmentRecord): Promise<void> {
    this.state.departments.set(department.id, { ...department });
  }

  async listDepartments(organizationId: string, facilityId?: string): Promise<DepartmentRecord[]> {
    return [...this.state.departments.values()]
      .filter(
        (d) => d.organizationId === organizationId && (!facilityId || d.facilityId === facilityId),
      )
      .map((d) => ({ ...d }));
  }

  async updateDepartment(
    organizationId: string,
    id: string,
    patch: Partial<DepartmentRecord>,
  ): Promise<DepartmentRecord | null> {
    const department = this.state.departments.get(id);
    if (!department || department.organizationId !== organizationId) return null;
    Object.assign(department, patch);
    return { ...department };
  }

  async deleteDepartment(organizationId: string, id: string): Promise<boolean> {
    const department = this.state.departments.get(id);
    if (!department || department.organizationId !== organizationId) return false;
    this.state.departments.delete(id);
    return true;
  }

  async createRoom(room: RoomRecord): Promise<void> {
    this.state.rooms.set(room.id, { ...room });
  }

  async listRooms(organizationId: string, facilityId?: string): Promise<RoomRecord[]> {
    return [...this.state.rooms.values()]
      .filter(
        (r) => r.organizationId === organizationId && (!facilityId || r.facilityId === facilityId),
      )
      .map((r) => ({ ...r }));
  }

  async updateRoom(
    organizationId: string,
    id: string,
    patch: Partial<RoomRecord>,
  ): Promise<RoomRecord | null> {
    const room = this.state.rooms.get(id);
    if (!room || room.organizationId !== organizationId) return null;
    Object.assign(room, patch);
    return { ...room };
  }

  async deleteRoom(organizationId: string, id: string): Promise<boolean> {
    const room = this.state.rooms.get(id);
    if (!room || room.organizationId !== organizationId) return false;
    this.state.rooms.delete(id);
    return true;
  }

  async listModules(
    organizationId: string,
  ): Promise<Array<{ moduleCode: string; enabled: boolean }>> {
    return [...this.state.modules.entries()]
      .filter(([key]) => key.startsWith(`${organizationId}:`))
      .map(([key, enabled]) => ({
        moduleCode: key.slice(organizationId.length + 1),
        enabled,
      }));
  }

  async setModule(organizationId: string, moduleCode: string, enabled: boolean): Promise<void> {
    this.state.modules.set(`${organizationId}:${moduleCode}`, enabled);
  }

  async audit(event: AuditEvent): Promise<void> {
    this.state.audit.push({ ...event });
  }

  async listAuditActions(organizationId: string): Promise<string[]> {
    return this.state.audit
      .filter((event) => event.organizationId === organizationId)
      .map((event) => event.action);
  }
}
