import type { Permission, Role } from "@clinicflow/shared";
import { applyTenantContext } from "../db/tenant-context";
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

/** Minimal pg-compatible surface (Pool, PoolClient, or a test adapter). */
export interface PgQueryable {
  query: (text: string, params?: unknown[]) => Promise<{ rows: Array<Record<string, unknown>> }>;
  connect?: () => Promise<PgQueryable & { release: () => void }>;
}

type Row = Record<string, unknown>;

/** Adapt a pg Pool to the minimal PgQueryable surface. */
export function pgPoolAdapter(pool: {
  query: (text: string, params?: unknown[]) => Promise<{ rows: Row[] }>;
  connect: () => Promise<{
    query: (text: string, params?: unknown[]) => Promise<{ rows: Row[] }>;
    release: () => void;
  }>;
}): PgQueryable {
  return {
    query: (text, params) => pool.query(text, params),
    connect: async () => {
      const client = await pool.connect();
      return {
        query: (text, params) => client.query(text, params),
        release: () => client.release(),
      };
    },
  };
}

const str = (row: Row, key: string): string => String(row[key]);
const strOrNull = (row: Row, key: string): string | null =>
  row[key] === null || row[key] === undefined ? null : String(row[key]);
const dateOrNull = (row: Row, key: string): Date | null =>
  row[key] ? new Date(row[key] as string) : null;

function mapOrganization(row: Row): OrganizationRecord {
  return {
    id: str(row, "id"),
    name: str(row, "name"),
    slug: str(row, "slug"),
    timezone: str(row, "timezone"),
    defaultCurrency: str(row, "default_currency"),
    defaultLocale: str(row, "default_locale"),
    status: str(row, "status"),
  };
}

function mapUser(row: Row): UserRecord {
  return {
    id: str(row, "id"),
    email: str(row, "email"),
    passwordHash: strOrNull(row, "password_hash"),
    displayName: str(row, "display_name"),
    phone: strOrNull(row, "phone"),
    mfaEnabled: Boolean(row["mfa_enabled"]),
    status: str(row, "status"),
    lastLoginAt: dateOrNull(row, "last_login_at"),
  };
}

function mapMembership(row: Row): MembershipRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    userId: str(row, "user_id"),
    status: str(row, "status") as MembershipRecord["status"],
    joinedAt: dateOrNull(row, "joined_at"),
  };
}

function mapSession(row: Row): SessionRecord {
  return {
    id: str(row, "id"),
    userId: str(row, "user_id"),
    organizationId: str(row, "organization_id"),
    membershipId: str(row, "membership_id"),
    familyId: str(row, "family_id"),
    refreshTokenHash: str(row, "refresh_token_hash"),
    status: str(row, "status") as SessionRecord["status"],
    expiresAt: new Date(row["expires_at"] as string),
    revokedAt: dateOrNull(row, "revoked_at"),
    replacedById: strOrNull(row, "replaced_by_id"),
  };
}

function mapAuthToken(row: Row): AuthTokenRecord {
  return {
    id: str(row, "id"),
    purpose: str(row, "purpose") as AuthTokenPurpose,
    userId: strOrNull(row, "user_id"),
    organizationId: strOrNull(row, "organization_id"),
    membershipId: strOrNull(row, "membership_id"),
    tokenHash: str(row, "token_hash"),
    payload: (row["payload"] as Record<string, unknown>) ?? {},
    expiresAt: new Date(row["expires_at"] as string),
    consumedAt: dateOrNull(row, "consumed_at"),
  };
}

function mapFacility(row: Row): FacilityRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    name: str(row, "name"),
    code: str(row, "code"),
    type: str(row, "type") as FacilityRecord["type"],
    addressLine: strOrNull(row, "address_line"),
    city: strOrNull(row, "city"),
    countryCode: str(row, "country_code"),
    phone: strOrNull(row, "phone"),
    timezone: str(row, "timezone"),
    status: str(row, "status"),
  };
}

function mapDepartment(row: Row): DepartmentRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    name: str(row, "name"),
    code: str(row, "code"),
  };
}

function mapRoom(row: Row): RoomRecord {
  return {
    id: str(row, "id"),
    organizationId: str(row, "organization_id"),
    facilityId: str(row, "facility_id"),
    departmentId: strOrNull(row, "department_id"),
    name: str(row, "name"),
    code: str(row, "code"),
  };
}

/**
 * PostgreSQL AuthStore. Tenant-owned queries only return rows inside
 * withTenant() transactions (RLS fail-closed otherwise). Global auth
 * tables (users, user_sessions, auth_tokens, user_mfa) are queried
 * by hashed token / user id.
 */
export class PgAuthStore implements AuthStore {
  constructor(private readonly db: PgQueryable) {}

  async withTenant<T>(organizationId: string, work: (tx: AuthStore) => Promise<T>): Promise<T> {
    return this.transaction(work, organizationId);
  }

  async withoutTenant<T>(work: (tx: AuthStore) => Promise<T>): Promise<T> {
    return this.transaction(work, null);
  }

  private async transaction<T>(
    work: (tx: AuthStore) => Promise<T>,
    organizationId: string | null,
  ): Promise<T> {
    const client = this.db.connect ? await this.db.connect() : null;
    const conn: PgQueryable = client ?? this.db;
    try {
      await conn.query("BEGIN");
      if (organizationId) {
        await applyTenantContext(conn, { organizationId });
      }
      const result = await work(new PgAuthStore(conn));
      await conn.query("COMMIT");
      return result;
    } catch (error) {
      await conn.query("ROLLBACK").catch(() => undefined);
      throw error;
    } finally {
      client?.release();
    }
  }

  private async one(text: string, params: unknown[]): Promise<Row | null> {
    const result = await this.db.query(text, params);
    return result.rows[0] ?? null;
  }

  async findOrganizationBySlug(slug: string): Promise<OrganizationRecord | null> {
    const row = await this.one("SELECT * FROM cf_auth_organization_by_slug($1)", [
      slug.toLowerCase(),
    ]);
    return row ? mapOrganization(row) : null;
  }

  async findOrganizationById(id: string): Promise<OrganizationRecord | null> {
    const row = await this.one(
      "SELECT id, name, slug, timezone, default_currency, default_locale, status FROM organizations WHERE id = $1 AND deleted_at IS NULL",
      [id],
    );
    return row ? mapOrganization(row) : null;
  }

  async createOrganization(org: OrganizationRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO organizations (id, name, slug, timezone, default_currency, default_locale, status)
       VALUES ($1, $2, $3, $4, $5, $6, $7)`,
      [
        org.id,
        org.name,
        org.slug,
        org.timezone,
        org.defaultCurrency,
        org.defaultLocale,
        org.status,
      ],
    );
  }

  async updateOrganization(
    id: string,
    patch: Partial<Omit<OrganizationRecord, "id" | "slug">>,
  ): Promise<OrganizationRecord | null> {
    const row = await this.one(
      `UPDATE organizations SET
         name = COALESCE($2, name),
         timezone = COALESCE($3, timezone),
         default_currency = COALESCE($4, default_currency),
         default_locale = COALESCE($5, default_locale),
         status = COALESCE($6, status),
         updated_at = now()
       WHERE id = $1 AND deleted_at IS NULL
       RETURNING id, name, slug, timezone, default_currency, default_locale, status`,
      [
        id,
        patch.name ?? null,
        patch.timezone ?? null,
        patch.defaultCurrency ?? null,
        patch.defaultLocale ?? null,
        patch.status ?? null,
      ],
    );
    return row ? mapOrganization(row) : null;
  }

  async findUserByEmail(email: string): Promise<UserRecord | null> {
    const row = await this.one(
      "SELECT * FROM users WHERE lower(email) = lower($1) AND deleted_at IS NULL",
      [email],
    );
    return row ? mapUser(row) : null;
  }

  async findUserById(id: string): Promise<UserRecord | null> {
    const row = await this.one("SELECT * FROM users WHERE id = $1 AND deleted_at IS NULL", [id]);
    return row ? mapUser(row) : null;
  }

  async createUser(user: UserRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO users (id, email, password_hash, display_name, phone, mfa_enabled, status)
       VALUES ($1, lower($2), $3, $4, $5, $6, $7)`,
      [
        user.id,
        user.email,
        user.passwordHash,
        user.displayName,
        user.phone,
        user.mfaEnabled,
        user.status,
      ],
    );
  }

  async updateUser(id: string, patch: Partial<UserRecord>): Promise<void> {
    await this.db.query(
      `UPDATE users SET
         password_hash = COALESCE($2, password_hash),
         display_name = COALESCE($3, display_name),
         phone = COALESCE($4, phone),
         mfa_enabled = COALESCE($5, mfa_enabled),
         status = COALESCE($6, status),
         last_login_at = COALESCE($7, last_login_at),
         updated_at = now()
       WHERE id = $1`,
      [
        id,
        patch.passwordHash ?? null,
        patch.displayName ?? null,
        patch.phone ?? null,
        patch.mfaEnabled ?? null,
        patch.status ?? null,
        patch.lastLoginAt ?? null,
      ],
    );
  }

  async createMembership(membership: MembershipRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO organization_memberships (id, organization_id, user_id, status, joined_at)
       VALUES ($1, $2, $3, $4, $5)`,
      [
        membership.id,
        membership.organizationId,
        membership.userId,
        membership.status,
        membership.joinedAt,
      ],
    );
  }

  async findMembership(organizationId: string, userId: string): Promise<MembershipRecord | null> {
    const row = await this.one(
      "SELECT * FROM organization_memberships WHERE organization_id = $1 AND user_id = $2",
      [organizationId, userId],
    );
    return row ? mapMembership(row) : null;
  }

  async findMembershipById(
    organizationId: string,
    membershipId: string,
  ): Promise<MembershipRecord | null> {
    const row = await this.one(
      "SELECT * FROM organization_memberships WHERE organization_id = $1 AND id = $2",
      [organizationId, membershipId],
    );
    return row ? mapMembership(row) : null;
  }

  async listMemberships(organizationId: string): Promise<MembershipRecord[]> {
    const result = await this.db.query(
      "SELECT * FROM organization_memberships WHERE organization_id = $1 ORDER BY created_at",
      [organizationId],
    );
    return result.rows.map(mapMembership);
  }

  async updateMembership(
    organizationId: string,
    membershipId: string,
    patch: Partial<MembershipRecord>,
  ): Promise<void> {
    await this.db.query(
      `UPDATE organization_memberships SET
         status = COALESCE($3, status),
         joined_at = COALESCE($4, joined_at),
         updated_at = now()
       WHERE organization_id = $1 AND id = $2`,
      [organizationId, membershipId, patch.status ?? null, patch.joinedAt ?? null],
    );
  }

  async listSystemRoles(): Promise<Array<{ role: Role; permissions: Permission[] }>> {
    const result = await this.db.query(
      `SELECT r.code AS role_code, p.code AS permission_code
       FROM roles r
       LEFT JOIN role_permissions rp ON rp.role_id = r.id
       LEFT JOIN permissions p ON p.id = rp.permission_id
       WHERE r.is_system = true AND r.organization_id IS NULL
       ORDER BY r.code, p.code`,
    );
    const byRole = new Map<Role, Permission[]>();
    for (const row of result.rows) {
      const role = str(row, "role_code") as Role;
      if (!byRole.has(role)) byRole.set(role, []);
      const permission = strOrNull(row, "permission_code");
      if (permission) byRole.get(role)?.push(permission as Permission);
    }
    return [...byRole.entries()].map(([role, permissions]) => ({ role, permissions }));
  }

  async replaceMembershipRoles(
    organizationId: string,
    membershipId: string,
    assignments: RoleAssignment[],
  ): Promise<void> {
    await this.db.query(
      "DELETE FROM membership_roles WHERE organization_id = $1 AND membership_id = $2",
      [organizationId, membershipId],
    );
    for (const assignment of assignments) {
      const inserted = await this.db.query(
        `INSERT INTO membership_roles (organization_id, membership_id, role_id, facility_id)
         SELECT $1, $2, r.id, $4 FROM roles r
         WHERE r.code = $3 AND r.is_system = true AND r.organization_id IS NULL
         RETURNING id`,
        [organizationId, membershipId, assignment.role, assignment.facilityId],
      );
      if (inserted.rows.length === 0) {
        throw new Error(`system role not seeded: ${assignment.role}`);
      }
    }
  }

  async getMembershipRoles(
    organizationId: string,
    membershipId: string,
  ): Promise<MembershipRoleRecord[]> {
    const result = await this.db.query(
      `SELECT r.code AS role_code, mr.facility_id, p.code AS permission_code
       FROM membership_roles mr
       JOIN roles r ON r.id = mr.role_id
       LEFT JOIN role_permissions rp ON rp.role_id = r.id
       LEFT JOIN permissions p ON p.id = rp.permission_id
       WHERE mr.organization_id = $1 AND mr.membership_id = $2
       ORDER BY r.code, p.code`,
      [organizationId, membershipId],
    );
    const grouped = new Map<string, MembershipRoleRecord>();
    for (const row of result.rows) {
      const role = str(row, "role_code") as Role;
      const facilityId = strOrNull(row, "facility_id");
      const key = `${role}:${facilityId ?? ""}`;
      if (!grouped.has(key)) grouped.set(key, { role, facilityId, permissions: [] });
      const permission = strOrNull(row, "permission_code");
      if (permission) grouped.get(key)?.permissions.push(permission as Permission);
    }
    return [...grouped.values()];
  }

  async createSession(session: SessionRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO user_sessions
         (id, user_id, organization_id, membership_id, family_id,
          refresh_token_hash, status, expires_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [
        session.id,
        session.userId,
        session.organizationId,
        session.membershipId,
        session.familyId,
        session.refreshTokenHash,
        session.status,
        session.expiresAt,
      ],
    );
  }

  async findSessionById(id: string): Promise<SessionRecord | null> {
    const row = await this.one("SELECT * FROM user_sessions WHERE id = $1", [id]);
    return row ? mapSession(row) : null;
  }

  async findSessionByRefreshHash(hash: string): Promise<SessionRecord | null> {
    const row = await this.one("SELECT * FROM user_sessions WHERE refresh_token_hash = $1", [hash]);
    return row ? mapSession(row) : null;
  }

  async updateSession(id: string, patch: Partial<SessionRecord>): Promise<void> {
    await this.db.query(
      `UPDATE user_sessions SET
         status = COALESCE($2, status),
         revoked_at = COALESCE($3, revoked_at),
         replaced_by_id = COALESCE($4, replaced_by_id),
         last_used_at = now()
       WHERE id = $1`,
      [id, patch.status ?? null, patch.revokedAt ?? null, patch.replacedById ?? null],
    );
  }

  async revokeSessionFamily(familyId: string): Promise<void> {
    await this.db.query(
      `UPDATE user_sessions SET status = 'revoked', revoked_at = now()
       WHERE family_id = $1 AND status = 'active'`,
      [familyId],
    );
  }

  async revokeUserSessions(userId: string, organizationId?: string): Promise<void> {
    await this.db.query(
      `UPDATE user_sessions SET status = 'revoked', revoked_at = now()
       WHERE user_id = $1 AND status = 'active'
         AND ($2::uuid IS NULL OR organization_id = $2)`,
      [userId, organizationId ?? null],
    );
  }

  async createAuthToken(token: AuthTokenRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO auth_tokens
         (id, purpose, user_id, organization_id, membership_id,
          token_hash, payload, expires_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb, $8)`,
      [
        token.id,
        token.purpose,
        token.userId,
        token.organizationId,
        token.membershipId,
        token.tokenHash,
        JSON.stringify(token.payload),
        token.expiresAt,
      ],
    );
  }

  async findAuthTokenByHash(hash: string): Promise<AuthTokenRecord | null> {
    const row = await this.one("SELECT * FROM auth_tokens WHERE token_hash = $1", [hash]);
    return row ? mapAuthToken(row) : null;
  }

  async consumeAuthToken(id: string): Promise<void> {
    await this.db.query(
      "UPDATE auth_tokens SET consumed_at = now() WHERE id = $1 AND consumed_at IS NULL",
      [id],
    );
  }

  async invalidateAuthTokens(userId: string, purpose: AuthTokenPurpose): Promise<void> {
    await this.db.query(
      `UPDATE auth_tokens SET consumed_at = now()
       WHERE user_id = $1 AND purpose = $2 AND consumed_at IS NULL`,
      [userId, purpose],
    );
  }

  async findMfa(userId: string): Promise<MfaRecord | null> {
    const row = await this.one("SELECT * FROM user_mfa WHERE user_id = $1", [userId]);
    if (!row) return null;
    return {
      userId: str(row, "user_id"),
      secretEncrypted: str(row, "secret_encrypted"),
      enabled: Boolean(row["enabled"]),
      recoveryCodeHashes: (row["recovery_code_hashes"] as string[]) ?? [],
      confirmedAt: dateOrNull(row, "confirmed_at"),
    };
  }

  async upsertMfa(record: MfaRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO user_mfa
         (user_id, secret_encrypted, enabled, recovery_code_hashes, confirmed_at)
       VALUES ($1, $2, $3, $4::jsonb, $5)
       ON CONFLICT (user_id) DO UPDATE SET
         secret_encrypted = EXCLUDED.secret_encrypted,
         enabled = EXCLUDED.enabled,
         recovery_code_hashes = EXCLUDED.recovery_code_hashes,
         confirmed_at = EXCLUDED.confirmed_at,
         updated_at = now()`,
      [
        record.userId,
        record.secretEncrypted,
        record.enabled,
        JSON.stringify(record.recoveryCodeHashes),
        record.confirmedAt,
      ],
    );
  }

  async deleteMfa(userId: string): Promise<void> {
    await this.db.query("DELETE FROM user_mfa WHERE user_id = $1", [userId]);
  }

  async createFacility(facility: FacilityRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO facilities
         (id, organization_id, name, code, type, address_line, city,
          country_code, phone, timezone, status)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
      [
        facility.id,
        facility.organizationId,
        facility.name,
        facility.code,
        facility.type,
        facility.addressLine,
        facility.city,
        facility.countryCode,
        facility.phone,
        facility.timezone,
        facility.status,
      ],
    );
  }

  async listFacilities(organizationId: string): Promise<FacilityRecord[]> {
    const result = await this.db.query(
      `SELECT * FROM facilities
       WHERE organization_id = $1 AND deleted_at IS NULL ORDER BY created_at`,
      [organizationId],
    );
    return result.rows.map(mapFacility);
  }

  async findFacility(organizationId: string, id: string): Promise<FacilityRecord | null> {
    const row = await this.one(
      `SELECT * FROM facilities
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL`,
      [organizationId, id],
    );
    return row ? mapFacility(row) : null;
  }

  async updateFacility(
    organizationId: string,
    id: string,
    patch: Partial<FacilityRecord>,
  ): Promise<FacilityRecord | null> {
    const row = await this.one(
      `UPDATE facilities SET
         name = COALESCE($3, name),
         code = COALESCE($4, code),
         type = COALESCE($5, type),
         address_line = COALESCE($6, address_line),
         city = COALESCE($7, city),
         country_code = COALESCE($8, country_code),
         phone = COALESCE($9, phone),
         timezone = COALESCE($10, timezone),
         status = COALESCE($11, status),
         updated_at = now()
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL
       RETURNING *`,
      [
        organizationId,
        id,
        patch.name ?? null,
        patch.code ?? null,
        patch.type ?? null,
        patch.addressLine ?? null,
        patch.city ?? null,
        patch.countryCode ?? null,
        patch.phone ?? null,
        patch.timezone ?? null,
        patch.status ?? null,
      ],
    );
    return row ? mapFacility(row) : null;
  }

  async createDepartment(department: DepartmentRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO departments (id, organization_id, facility_id, name, code)
       VALUES ($1, $2, $3, $4, $5)`,
      [
        department.id,
        department.organizationId,
        department.facilityId,
        department.name,
        department.code,
      ],
    );
  }

  async listDepartments(organizationId: string, facilityId?: string): Promise<DepartmentRecord[]> {
    const result = await this.db.query(
      `SELECT * FROM departments
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR facility_id = $2)
       ORDER BY created_at`,
      [organizationId, facilityId ?? null],
    );
    return result.rows.map(mapDepartment);
  }

  async updateDepartment(
    organizationId: string,
    id: string,
    patch: Partial<DepartmentRecord>,
  ): Promise<DepartmentRecord | null> {
    const row = await this.one(
      `UPDATE departments SET
         name = COALESCE($3, name), code = COALESCE($4, code), updated_at = now()
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL
       RETURNING *`,
      [organizationId, id, patch.name ?? null, patch.code ?? null],
    );
    return row ? mapDepartment(row) : null;
  }

  async deleteDepartment(organizationId: string, id: string): Promise<boolean> {
    const result = await this.db.query(
      `UPDATE departments SET deleted_at = now(), updated_at = now()
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL
       RETURNING id`,
      [organizationId, id],
    );
    return result.rows.length > 0;
  }

  async createRoom(room: RoomRecord): Promise<void> {
    await this.db.query(
      `INSERT INTO rooms (id, organization_id, facility_id, department_id, name, code)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [room.id, room.organizationId, room.facilityId, room.departmentId, room.name, room.code],
    );
  }

  async listRooms(organizationId: string, facilityId?: string): Promise<RoomRecord[]> {
    const result = await this.db.query(
      `SELECT * FROM rooms
       WHERE organization_id = $1 AND deleted_at IS NULL
         AND ($2::uuid IS NULL OR facility_id = $2)
       ORDER BY created_at`,
      [organizationId, facilityId ?? null],
    );
    return result.rows.map(mapRoom);
  }

  async updateRoom(
    organizationId: string,
    id: string,
    patch: Partial<RoomRecord>,
  ): Promise<RoomRecord | null> {
    const row = await this.one(
      `UPDATE rooms SET
         department_id = COALESCE($3, department_id),
         name = COALESCE($4, name), code = COALESCE($5, code), updated_at = now()
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL
       RETURNING *`,
      [organizationId, id, patch.departmentId ?? null, patch.name ?? null, patch.code ?? null],
    );
    return row ? mapRoom(row) : null;
  }

  async deleteRoom(organizationId: string, id: string): Promise<boolean> {
    const result = await this.db.query(
      `UPDATE rooms SET deleted_at = now(), updated_at = now()
       WHERE organization_id = $1 AND id = $2 AND deleted_at IS NULL
       RETURNING id`,
      [organizationId, id],
    );
    return result.rows.length > 0;
  }

  async listModules(
    organizationId: string,
  ): Promise<Array<{ moduleCode: string; enabled: boolean }>> {
    const result = await this.db.query(
      "SELECT module_code, enabled FROM organization_modules WHERE organization_id = $1",
      [organizationId],
    );
    return result.rows.map((row) => ({
      moduleCode: str(row, "module_code"),
      enabled: Boolean(row["enabled"]),
    }));
  }

  async setModule(organizationId: string, moduleCode: string, enabled: boolean): Promise<void> {
    await this.db.query(
      `INSERT INTO organization_modules (organization_id, module_code, enabled)
       VALUES ($1, $2, $3)
       ON CONFLICT (organization_id, module_code)
       DO UPDATE SET enabled = EXCLUDED.enabled, updated_at = now()`,
      [organizationId, moduleCode, enabled],
    );
  }

  async audit(event: AuditEvent): Promise<void> {
    await this.db.query(
      `INSERT INTO audit_logs
         (organization_id, facility_id, actor_user_id, action,
          entity_type, entity_id, after, ip_address, user_agent)
       VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb, $8, $9)`,
      [
        event.organizationId,
        event.facilityId ?? null,
        event.actorUserId ?? null,
        event.action,
        event.entityType,
        event.entityId ?? null,
        event.after ? JSON.stringify(event.after) : null,
        event.ipAddress ?? null,
        event.userAgent ?? null,
      ],
    );
  }

  async listAuditActions(organizationId: string): Promise<string[]> {
    const result = await this.db.query(
      "SELECT action FROM audit_logs WHERE organization_id = $1 ORDER BY created_at",
      [organizationId],
    );
    return result.rows.map((row) => str(row, "action"));
  }
}
