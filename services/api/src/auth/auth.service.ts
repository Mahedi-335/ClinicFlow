import { randomUUID } from "node:crypto";
import {
  MODULES,
  STAFF_ASSIGNABLE_ROLES,
  type InviteUserInput,
  type LoginInput,
  type ModuleCode,
  type Permission,
  type RegisterOrganizationInput,
  type RoleAssignmentInput,
} from "@clinicflow/shared";
import {
  ACCESS_TOKEN_TTL_SECONDS,
  decryptSecret,
  encryptSecret,
  hashPassword,
  hashRecoveryCode,
  hashToken,
  newOpaqueToken,
  newRecoveryCodes,
  newTotpSecret,
  signAccessToken,
  verifyPassword,
  verifyTotp,
} from "./crypto";
import type { EmailProvider } from "./email";
import type {
  AuthStore,
  MembershipRecord,
  MembershipRoleRecord,
  OrganizationRecord,
  SessionRecord,
  UserRecord,
} from "./store";

export class AuthError extends Error {
  constructor(
    readonly statusCode: number,
    message: string,
  ) {
    super(message);
  }
}

export interface RequestMeta {
  ipAddress?: string | null;
  userAgent?: string | null;
}

export interface Principal {
  userId: string;
  organizationId: string;
  membershipId: string;
  sessionId: string;
  email: string;
  displayName: string;
  roles: MembershipRoleRecord[];
}

export interface SessionTokens {
  accessToken: string;
  accessTokenExpiresInSeconds: number;
  refreshToken: string;
  organization: OrganizationRecord;
  user: { id: string; email: string; displayName: string };
  membershipId: string;
  roles: MembershipRoleRecord[];
}

const REFRESH_TTL_MS = 30 * 24 * 60 * 60 * 1000;
const RESET_TTL_MS = 60 * 60 * 1000;
const INVITE_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const MFA_CHALLENGE_TTL_MS = 5 * 60 * 1000;

function publicUser(user: UserRecord): SessionTokens["user"] {
  return { id: user.id, email: user.email, displayName: user.displayName };
}

/** Permission check with facility scoping: an org-wide assignment
 *  (facilityId null) grants everywhere; a facility-scoped assignment
 *  grants only for that facility. No facility context means the
 *  route needs an org-wide grant. */
export function principalHasPermission(
  principal: Principal,
  permission: Permission,
  facilityId?: string | null,
): boolean {
  return principal.roles.some(
    (assignment) =>
      assignment.permissions.includes(permission) &&
      (assignment.facilityId === null ||
        (facilityId != null && assignment.facilityId === facilityId)),
  );
}

export type PermissionScope =
  | { allowed: true; facilityId: string | null }
  | { allowed: false; reason: "missing-permission" | "facility-context-required" };

/**
 * Permission check for org-level routes that carry no facility of
 * their own (patient registry, practitioner list, diagnostic
 * catalog, notification preferences — records shared by every
 * facility in the organization, so there is no facility partition
 * to leak across).
 *
 * - An explicit facilityId must match a grant: a facility-scoped
 *   assignment for another facility never satisfies it.
 * - With no facilityId, an org-wide grant satisfies it, and so does
 *   a facility-scoped grant when every grant carrying the permission
 *   is scoped to exactly one facility (unambiguous implied scope).
 * - Scoped to two or more facilities with no facilityId fails
 *   closed: the client must say which facility it is acting for.
 *
 * Facility-partitioned data (appointments, queue, billing,
 * encounters, reports) must NOT use this: those routes keep
 * requiring an explicit facilityId via principalHasPermission.
 */
export function resolvePermissionScope(
  principal: Principal,
  permission: Permission,
  facilityId?: string | null,
): PermissionScope {
  if (facilityId != null) {
    return principalHasPermission(principal, permission, facilityId)
      ? { allowed: true, facilityId }
      : { allowed: false, reason: "missing-permission" };
  }
  const grants = principal.roles.filter((assignment) =>
    assignment.permissions.includes(permission),
  );
  if (grants.length === 0) return { allowed: false, reason: "missing-permission" };
  if (grants.some((assignment) => assignment.facilityId === null)) {
    return { allowed: true, facilityId: null };
  }
  const facilities = new Set(grants.map((assignment) => assignment.facilityId));
  if (facilities.size === 1) {
    return { allowed: true, facilityId: [...facilities][0] };
  }
  return { allowed: false, reason: "facility-context-required" };
}

export function principalHasPermissionInScope(
  principal: Principal,
  permission: Permission,
  facilityId?: string | null,
): boolean {
  return resolvePermissionScope(principal, permission, facilityId).allowed;
}

/**
 * Staff-management guard rails, enforced here in the service (not
 * only in the request schemas or the app UI) so a direct API call
 * cannot bypass them:
 * - invite / role assignment can never grant `organization_owner`
 *   (created only by organization registration) or `patient`
 *   (not a staff role);
 * - nobody can change their own roles, suspend or revoke
 *   themselves (checked in setMembershipStatus);
 * - the last active organization owner cannot be suspended,
 *   revoked or demoted, so an organization can never be left
 *   with nobody able to manage it.
 */
function assertStaffAssignableRole(role: string): void {
  if (!(STAFF_ASSIGNABLE_ROLES as readonly string[]).includes(role)) {
    throw new AuthError(403, `role cannot be granted to staff: ${role}`);
  }
}

function isOrgWideOwner(assignment: { role: string; facilityId: string | null }): boolean {
  return assignment.role === "organization_owner" && assignment.facilityId === null;
}

/** Count active memberships holding an org-wide owner grant. A
 *  facility-scoped owner grant does not count: it cannot manage
 *  the organization as a whole. Invited/suspended/revoked owners
 *  do not count either. */
async function countActiveOrgOwners(tx: AuthStore, organizationId: string): Promise<number> {
  const memberships = await tx.listMemberships(organizationId);
  let count = 0;
  for (const membership of memberships) {
    if (membership.status !== "active") continue;
    const roles = await tx.getMembershipRoles(organizationId, membership.id);
    if (roles.some(isOrgWideOwner)) count += 1;
  }
  return count;
}

/** Reject removing org-wide ownership from the last active owner. */
async function assertNotLastActiveOwner(
  tx: AuthStore,
  organizationId: string,
  membership: MembershipRecord,
  verb: string,
): Promise<void> {
  if (membership.status !== "active") return;
  const roles = await tx.getMembershipRoles(organizationId, membership.id);
  if (!roles.some(isOrgWideOwner)) return;
  if ((await countActiveOrgOwners(tx, organizationId)) <= 1) {
    throw new AuthError(409, `cannot ${verb} the last active organization owner`);
  }
}

export class AuthService {
  constructor(
    private readonly store: AuthStore,
    private readonly email: EmailProvider,
  ) {}

  private async issueSession(
    tx: AuthStore,
    user: UserRecord,
    organization: OrganizationRecord,
    membership: MembershipRecord,
    familyId: string = randomUUID(),
  ): Promise<SessionTokens> {
    const { token, tokenHash } = newOpaqueToken();
    const session: SessionRecord = {
      id: randomUUID(),
      userId: user.id,
      organizationId: organization.id,
      membershipId: membership.id,
      familyId,
      refreshTokenHash: tokenHash,
      status: "active",
      expiresAt: new Date(Date.now() + REFRESH_TTL_MS),
      revokedAt: null,
      replacedById: null,
    };
    await tx.createSession(session);
    const roles = await tx.getMembershipRoles(organization.id, membership.id);
    return {
      accessToken: signAccessToken({
        sub: user.id,
        org: organization.id,
        mid: membership.id,
        sid: session.id,
      }),
      accessTokenExpiresInSeconds: ACCESS_TOKEN_TTL_SECONDS,
      refreshToken: token,
      organization,
      user: publicUser(user),
      membershipId: membership.id,
      roles,
    };
  }

  async registerOrganization(
    input: RegisterOrganizationInput,
    meta: RequestMeta = {},
  ): Promise<SessionTokens> {
    const existingOrg = await this.store.findOrganizationBySlug(input.organizationSlug);
    if (existingOrg) {
      throw new AuthError(409, "organization slug is already taken");
    }
    const existingUser = await this.store.findUserByEmail(input.ownerEmail);
    if (existingUser) {
      throw new AuthError(409, "email is already registered");
    }
    const organization: OrganizationRecord = {
      id: randomUUID(),
      name: input.organizationName,
      slug: input.organizationSlug,
      timezone: input.timezone,
      defaultCurrency: input.defaultCurrency,
      defaultLocale: input.defaultLocale,
      status: "active",
    };
    const user: UserRecord = {
      id: randomUUID(),
      email: input.ownerEmail,
      passwordHash: await hashPassword(input.ownerPassword),
      displayName: input.ownerDisplayName,
      phone: null,
      mfaEnabled: false,
      status: "active",
      lastLoginAt: new Date(),
    };
    const membership: MembershipRecord = {
      id: randomUUID(),
      organizationId: organization.id,
      userId: user.id,
      status: "active",
      joinedAt: new Date(),
    };
    // Tenant context = the new organization id, so RLS admits the
    // organization/membership/role rows being created for it.
    return this.store.withTenant(organization.id, async (tx) => {
      await tx.createOrganization(organization);
      await tx.createUser(user);
      await tx.createMembership(membership);
      await tx.replaceMembershipRoles(organization.id, membership.id, [
        { role: "organization_owner", facilityId: null },
      ]);
      for (const moduleCode of MODULES) {
        await tx.setModule(organization.id, moduleCode, true);
      }
      if (input.facility) {
        await tx.createFacility({
          id: randomUUID(),
          organizationId: organization.id,
          name: input.facility.name,
          code: input.facility.code,
          type: input.facility.type,
          addressLine: null,
          city: input.facility.city ?? null,
          countryCode: "BD",
          phone: input.facility.phone ?? null,
          timezone: input.timezone,
          status: "active",
        });
      }
      await tx.audit({
        organizationId: organization.id,
        actorUserId: user.id,
        action: "organization.registered",
        entityType: "organization",
        entityId: organization.id,
        after: { slug: organization.slug },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return this.issueSession(tx, user, organization, membership);
    });
  }

  async login(
    input: LoginInput,
    meta: RequestMeta = {},
  ): Promise<SessionTokens | { mfaRequired: true; challengeToken: string }> {
    const organization = await this.store.findOrganizationBySlug(input.organizationSlug);
    const user = await this.store.findUserByEmail(input.email);
    const passwordOk = user ? await verifyPassword(input.password, user.passwordHash) : false;
    if (!organization || organization.status !== "active" || !user || !passwordOk) {
      if (organization && user) {
        await this.store
          .withTenant(organization.id, (tx) =>
            tx.audit({
              organizationId: organization.id,
              actorUserId: user.id,
              action: "auth.login_failed",
              entityType: "user",
              entityId: user.id,
              ipAddress: meta.ipAddress,
              userAgent: meta.userAgent,
            }),
          )
          .catch(() => undefined);
      }
      throw new AuthError(401, "invalid organization, email or password");
    }
    if (user.status !== "active") {
      throw new AuthError(403, "account is not active");
    }
    return this.store.withTenant(organization.id, async (tx) => {
      const membership = await tx.findMembership(organization.id, user.id);
      if (!membership || membership.status !== "active") {
        throw new AuthError(403, "no active membership in this organization");
      }
      const mfa = await tx.findMfa(user.id);
      if (mfa?.enabled) {
        const { token, tokenHash } = newOpaqueToken();
        await tx.createAuthToken({
          id: randomUUID(),
          purpose: "mfa_challenge",
          userId: user.id,
          organizationId: organization.id,
          membershipId: membership.id,
          tokenHash,
          payload: {},
          expiresAt: new Date(Date.now() + MFA_CHALLENGE_TTL_MS),
          consumedAt: null,
        });
        await tx.audit({
          organizationId: organization.id,
          actorUserId: user.id,
          action: "auth.mfa_challenge_issued",
          entityType: "user",
          entityId: user.id,
          ipAddress: meta.ipAddress,
          userAgent: meta.userAgent,
        });
        return { mfaRequired: true as const, challengeToken: token };
      }
      await tx.updateUser(user.id, { lastLoginAt: new Date() });
      await tx.audit({
        organizationId: organization.id,
        actorUserId: user.id,
        action: "auth.login",
        entityType: "user",
        entityId: user.id,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return this.issueSession(tx, user, organization, membership);
    });
  }

  async verifyMfaChallenge(
    challengeToken: string,
    code: string,
    meta: RequestMeta = {},
  ): Promise<SessionTokens> {
    const record = await this.store.findAuthTokenByHash(hashToken(challengeToken));
    if (
      !record ||
      record.purpose !== "mfa_challenge" ||
      record.consumedAt ||
      record.expiresAt.getTime() < Date.now() ||
      !record.userId ||
      !record.organizationId ||
      !record.membershipId
    ) {
      throw new AuthError(401, "invalid or expired MFA challenge");
    }
    const user = await this.store.findUserById(record.userId);
    const mfa = await this.store.findMfa(record.userId);
    if (!user || !mfa?.enabled) throw new AuthError(401, "MFA is not enabled");
    const secret = decryptSecret(mfa.secretEncrypted);
    const totpOk = verifyTotp(secret, code);
    const recoveryHash = hashRecoveryCode(code);
    const recoveryOk = !totpOk && mfa.recoveryCodeHashes.includes(recoveryHash);
    if (!totpOk && !recoveryOk) {
      throw new AuthError(401, "invalid MFA code");
    }
    const organizationId = record.organizationId;
    const membershipId = record.membershipId;
    return this.store.withTenant(organizationId, async (tx) => {
      await tx.consumeAuthToken(record.id);
      if (recoveryOk) {
        await tx.upsertMfa({
          ...mfa,
          recoveryCodeHashes: mfa.recoveryCodeHashes.filter((hash) => hash !== recoveryHash),
        });
      }
      const organization = await tx.findOrganizationById(organizationId);
      const membership = await tx.findMembershipById(organizationId, membershipId);
      if (!organization || !membership || membership.status !== "active") {
        throw new AuthError(403, "no active membership in this organization");
      }
      await tx.updateUser(user.id, { lastLoginAt: new Date() });
      await tx.audit({
        organizationId,
        actorUserId: user.id,
        action: recoveryOk ? "auth.mfa_recovery_code_used" : "auth.mfa_verified",
        entityType: "user",
        entityId: user.id,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return this.issueSession(tx, user, organization, membership);
    });
  }

  async refresh(refreshToken: string, meta: RequestMeta = {}): Promise<SessionTokens> {
    const session = await this.store.findSessionByRefreshHash(hashToken(refreshToken));
    if (!session) throw new AuthError(401, "invalid refresh token");
    if (session.status === "rotated") {
      // Reuse of an already-rotated token: treat as theft, kill family.
      await this.store.withoutTenant(async (tx) => {
        await tx.revokeSessionFamily(session.familyId);
      });
      await this.store
        .withTenant(session.organizationId, (tx) =>
          tx.audit({
            organizationId: session.organizationId,
            actorUserId: session.userId,
            action: "auth.refresh_reuse_detected",
            entityType: "user_session",
            entityId: session.id,
            ipAddress: meta.ipAddress,
            userAgent: meta.userAgent,
          }),
        )
        .catch(() => undefined);
      throw new AuthError(401, "refresh token reuse detected; session revoked");
    }
    if (session.status !== "active" || session.expiresAt.getTime() < Date.now()) {
      throw new AuthError(401, "refresh token is no longer valid");
    }
    const user = await this.store.findUserById(session.userId);
    if (!user || user.status !== "active") {
      throw new AuthError(403, "account is not active");
    }
    return this.store.withTenant(session.organizationId, async (tx) => {
      const organization = await tx.findOrganizationById(session.organizationId);
      const membership = await tx.findMembershipById(session.organizationId, session.membershipId);
      if (!organization || !membership || membership.status !== "active") {
        await tx.revokeSessionFamily(session.familyId);
        throw new AuthError(403, "no active membership in this organization");
      }
      const tokens = await this.issueSession(tx, user, organization, membership, session.familyId);
      const newSession = await tx.findSessionByRefreshHash(hashToken(tokens.refreshToken));
      await tx.updateSession(session.id, {
        status: "rotated",
        replacedById: newSession?.id ?? null,
      });
      await tx.audit({
        organizationId: session.organizationId,
        actorUserId: user.id,
        action: "auth.refresh",
        entityType: "user_session",
        entityId: session.id,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return tokens;
    });
  }

  async logout(refreshToken: string, meta: RequestMeta = {}): Promise<void> {
    const session = await this.store.findSessionByRefreshHash(hashToken(refreshToken));
    if (!session) return; // idempotent: unknown token is already logged out
    await this.store.withTenant(session.organizationId, async (tx) => {
      await tx.updateSession(session.id, {
        status: "revoked",
        revokedAt: new Date(),
      });
      await tx.audit({
        organizationId: session.organizationId,
        actorUserId: session.userId,
        action: "auth.logout",
        entityType: "user_session",
        entityId: session.id,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
    });
  }

  async requestPasswordReset(email: string): Promise<void> {
    const user = await this.store.findUserByEmail(email);
    if (!user) return; // never reveal whether the email exists
    const { token, tokenHash } = newOpaqueToken();
    await this.store.withoutTenant(async (tx) => {
      await tx.invalidateAuthTokens(user.id, "password_reset");
      await tx.createAuthToken({
        id: randomUUID(),
        purpose: "password_reset",
        userId: user.id,
        organizationId: null,
        membershipId: null,
        tokenHash,
        payload: {},
        expiresAt: new Date(Date.now() + RESET_TTL_MS),
        consumedAt: null,
      });
    });
    await this.email.sendPasswordReset(user.email, token);
  }

  async confirmPasswordReset(token: string, newPassword: string): Promise<void> {
    const record = await this.store.findAuthTokenByHash(hashToken(token));
    if (
      !record ||
      record.purpose !== "password_reset" ||
      record.consumedAt ||
      record.expiresAt.getTime() < Date.now() ||
      !record.userId
    ) {
      throw new AuthError(401, "invalid or expired reset token");
    }
    const userId = record.userId;
    await this.store.withoutTenant(async (tx) => {
      await tx.consumeAuthToken(record.id);
      await tx.updateUser(userId, {
        passwordHash: await hashPassword(newPassword),
      });
      await tx.revokeUserSessions(userId);
    });
  }

  async enrolMfa(principal: Principal): Promise<{ secret: string; otpauthUrl: string }> {
    const existing = await this.store.findMfa(principal.userId);
    if (existing?.enabled) throw new AuthError(409, "MFA is already enabled");
    const secret = newTotpSecret();
    await this.store.withoutTenant(async (tx) => {
      await tx.upsertMfa({
        userId: principal.userId,
        secretEncrypted: encryptSecret(secret),
        enabled: false,
        recoveryCodeHashes: [],
        confirmedAt: null,
      });
    });
    const label = encodeURIComponent(`ClinicFlow:${principal.email}`);
    return {
      secret,
      otpauthUrl: `otpauth://totp/${label}?secret=${secret}&issuer=ClinicFlow&digits=6&period=30`,
    };
  }

  async confirmMfa(
    principal: Principal,
    code: string,
    meta: RequestMeta = {},
  ): Promise<{ recoveryCodes: string[] }> {
    const mfa = await this.store.findMfa(principal.userId);
    if (!mfa || mfa.enabled) throw new AuthError(409, "no pending MFA enrolment");
    if (!verifyTotp(decryptSecret(mfa.secretEncrypted), code)) {
      throw new AuthError(401, "invalid MFA code");
    }
    const recoveryCodes = newRecoveryCodes();
    await this.store.withTenant(principal.organizationId, async (tx) => {
      await tx.upsertMfa({
        ...mfa,
        enabled: true,
        recoveryCodeHashes: recoveryCodes.map(hashRecoveryCode),
        confirmedAt: new Date(),
      });
      await tx.updateUser(principal.userId, { mfaEnabled: true });
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "auth.mfa_enabled",
        entityType: "user",
        entityId: principal.userId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
    });
    return { recoveryCodes };
  }

  async disableMfa(principal: Principal, code: string, meta: RequestMeta = {}): Promise<void> {
    const mfa = await this.store.findMfa(principal.userId);
    if (!mfa?.enabled) throw new AuthError(409, "MFA is not enabled");
    if (!verifyTotp(decryptSecret(mfa.secretEncrypted), code)) {
      throw new AuthError(401, "invalid MFA code");
    }
    await this.store.withTenant(principal.organizationId, async (tx) => {
      await tx.deleteMfa(principal.userId);
      await tx.updateUser(principal.userId, { mfaEnabled: false });
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "auth.mfa_disabled",
        entityType: "user",
        entityId: principal.userId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
    });
  }

  async inviteUser(
    principal: Principal,
    input: InviteUserInput,
    meta: RequestMeta = {},
  ): Promise<{ membershipId: string; email: string; status: string }> {
    assertStaffAssignableRole(input.role);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const organization = await tx.findOrganizationById(principal.organizationId);
      if (!organization) throw new AuthError(404, "organization not found");
      // A facility-scoped grant must name a real facility of this
      // organization; a bogus or other-organization id would create
      // a useless grant (and a dangling audit facility). Checked
      // before creating the user/membership so a bad invite leaves
      // nothing behind.
      if (
        input.facilityId != null &&
        !(await tx.findFacility(principal.organizationId, input.facilityId))
      ) {
        throw new AuthError(400, "facility not found in this organization");
      }
      let user = await tx.findUserByEmail(input.email);
      if (!user) {
        user = {
          id: randomUUID(),
          email: input.email,
          passwordHash: null,
          displayName: input.displayName,
          phone: null,
          mfaEnabled: false,
          status: "invited",
          lastLoginAt: null,
        };
        await tx.createUser(user);
      }
      let membership = await tx.findMembership(principal.organizationId, user.id);
      if (membership?.status === "active") {
        throw new AuthError(409, "user is already an active member");
      }
      if (!membership) {
        membership = {
          id: randomUUID(),
          organizationId: principal.organizationId,
          userId: user.id,
          status: "invited",
          joinedAt: null,
        };
        await tx.createMembership(membership);
      } else {
        await tx.updateMembership(principal.organizationId, membership.id, {
          status: "invited",
        });
        membership = { ...membership, status: "invited" };
      }
      await tx.replaceMembershipRoles(principal.organizationId, membership.id, [
        { role: input.role, facilityId: input.facilityId ?? null },
      ]);
      const { token, tokenHash } = newOpaqueToken();
      await tx.invalidateAuthTokens(user.id, "invitation");
      await tx.createAuthToken({
        id: randomUUID(),
        purpose: "invitation",
        userId: user.id,
        organizationId: principal.organizationId,
        membershipId: membership.id,
        tokenHash,
        payload: {},
        expiresAt: new Date(Date.now() + INVITE_TTL_MS),
        consumedAt: null,
      });
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: input.facilityId ?? null,
        actorUserId: principal.userId,
        action: "user.invited",
        entityType: "organization_membership",
        entityId: membership.id,
        after: { email: input.email, role: input.role },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      await this.email.sendInvitation(input.email, organization.name, token);
      return { membershipId: membership.id, email: input.email, status: "invited" };
    });
  }

  async acceptInvitation(
    token: string,
    password: string,
    displayName?: string,
    meta: RequestMeta = {},
  ): Promise<SessionTokens> {
    const record = await this.store.findAuthTokenByHash(hashToken(token));
    if (
      !record ||
      record.purpose !== "invitation" ||
      record.consumedAt ||
      record.expiresAt.getTime() < Date.now() ||
      !record.userId ||
      !record.organizationId ||
      !record.membershipId
    ) {
      throw new AuthError(401, "invalid or expired invitation");
    }
    const user = await this.store.findUserById(record.userId);
    if (!user) throw new AuthError(401, "invited user not found");
    const organizationId = record.organizationId;
    const membershipId = record.membershipId;
    return this.store.withTenant(organizationId, async (tx) => {
      await tx.consumeAuthToken(record.id);
      const updatedUser: UserRecord = {
        ...user,
        passwordHash: await hashPassword(password),
        displayName: displayName ?? user.displayName,
        status: "active",
        lastLoginAt: new Date(),
      };
      await tx.updateUser(user.id, {
        passwordHash: updatedUser.passwordHash,
        displayName: updatedUser.displayName,
        status: "active",
        lastLoginAt: updatedUser.lastLoginAt,
      });
      await tx.updateMembership(organizationId, membershipId, {
        status: "active",
        joinedAt: new Date(),
      });
      const organization = await tx.findOrganizationById(organizationId);
      const membership = await tx.findMembershipById(organizationId, membershipId);
      if (!organization || !membership) {
        throw new AuthError(404, "organization or membership not found");
      }
      await tx.audit({
        organizationId,
        actorUserId: user.id,
        action: "user.invitation_accepted",
        entityType: "organization_membership",
        entityId: membershipId,
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return this.issueSession(tx, updatedUser, organization, membership);
    });
  }

  async setMembershipStatus(
    principal: Principal,
    membershipId: string,
    status: "active" | "suspended" | "revoked",
    meta: RequestMeta = {},
  ): Promise<MembershipRecord> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const membership = await tx.findMembershipById(principal.organizationId, membershipId);
      if (!membership) throw new AuthError(404, "membership not found");
      if (membership.userId === principal.userId && status !== "active") {
        throw new AuthError(409, "you cannot suspend or revoke your own membership");
      }
      if (status !== "active") {
        await assertNotLastActiveOwner(
          tx,
          principal.organizationId,
          membership,
          status === "suspended" ? "suspend" : "revoke",
        );
      }
      await tx.updateMembership(principal.organizationId, membershipId, { status });
      if (status !== "active") {
        await tx.revokeUserSessions(membership.userId, principal.organizationId);
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action:
          status === "suspended"
            ? "user.suspended"
            : status === "revoked"
              ? "user.revoked"
              : "user.reactivated",
        entityType: "organization_membership",
        entityId: membershipId,
        after: { status },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { ...membership, status };
    });
  }

  async assignRoles(
    principal: Principal,
    membershipId: string,
    input: RoleAssignmentInput,
    meta: RequestMeta = {},
  ): Promise<MembershipRoleRecord[]> {
    for (const assignment of input.assignments) {
      assertStaffAssignableRole(assignment.role);
    }
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const membership = await tx.findMembershipById(principal.organizationId, membershipId);
      if (!membership) throw new AuthError(404, "membership not found");
      // No self-service role changes at all: stripping your own
      // roles could lock the organization out, and adding roles to
      // yourself would break role separations (e.g. an administrator
      // granting themselves clinical roles). Another manager must
      // make the change.
      if (membership.userId === principal.userId) {
        throw new AuthError(409, "you cannot change your own roles");
      }
      // Replacing an active owner's roles demotes them (owner can
      // never be re-granted here), so protect the last one.
      await assertNotLastActiveOwner(tx, principal.organizationId, membership, "demote");
      for (const assignment of input.assignments) {
        if (assignment.facilityId) {
          const facility = await tx.findFacility(principal.organizationId, assignment.facilityId);
          if (!facility) throw new AuthError(400, "facility not found");
        }
      }
      await tx.replaceMembershipRoles(principal.organizationId, membershipId, input.assignments);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "user.roles_changed",
        entityType: "organization_membership",
        entityId: membershipId,
        after: { assignments: input.assignments },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return tx.getMembershipRoles(principal.organizationId, membershipId);
    });
  }

  async listMembers(principal: Principal): Promise<
    Array<{
      membershipId: string;
      userId: string;
      email: string;
      displayName: string;
      status: string;
      roles: MembershipRoleRecord[];
    }>
  > {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const memberships = await tx.listMemberships(principal.organizationId);
      const result = [];
      for (const membership of memberships) {
        const user = await tx.findUserById(membership.userId);
        result.push({
          membershipId: membership.id,
          userId: membership.userId,
          email: user?.email ?? "",
          displayName: user?.displayName ?? "",
          status: membership.status,
          roles: await tx.getMembershipRoles(principal.organizationId, membership.id),
        });
      }
      return result;
    });
  }

  async listModules(
    principal: Principal,
  ): Promise<Array<{ moduleCode: ModuleCode; enabled: boolean }>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const rows = await tx.listModules(principal.organizationId);
      const byCode = new Map(rows.map((row) => [row.moduleCode, row.enabled]));
      return MODULES.map((moduleCode) => ({
        moduleCode,
        enabled: byCode.get(moduleCode) ?? true,
      }));
    });
  }

  async setModule(
    principal: Principal,
    moduleCode: ModuleCode,
    enabled: boolean,
    meta: RequestMeta = {},
  ): Promise<{ moduleCode: ModuleCode; enabled: boolean }> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await tx.setModule(principal.organizationId, moduleCode, enabled);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: enabled ? "module.enabled" : "module.disabled",
        entityType: "organization_module",
        after: { moduleCode, enabled },
        ipAddress: meta.ipAddress,
        userAgent: meta.userAgent,
      });
      return { moduleCode, enabled };
    });
  }

  /** Resolve the authenticated principal; used by the guard. Session
   *  and membership are re-checked on every request so suspension,
   *  revocation and role changes take effect immediately. */
  async resolvePrincipal(claims: {
    sub: string;
    org: string;
    mid: string;
    sid: string;
  }): Promise<Principal | null> {
    const session = await this.store.findSessionById(claims.sid);
    if (
      !session ||
      session.status !== "active" ||
      session.expiresAt.getTime() < Date.now() ||
      session.userId !== claims.sub ||
      session.organizationId !== claims.org ||
      session.membershipId !== claims.mid
    ) {
      return null;
    }
    const user = await this.store.findUserById(claims.sub);
    if (!user || user.status !== "active") return null;
    return this.store.withTenant(claims.org, async (tx) => {
      const membership = await tx.findMembershipById(claims.org, claims.mid);
      if (!membership || membership.status !== "active") return null;
      const roles = await tx.getMembershipRoles(claims.org, claims.mid);
      return {
        userId: user.id,
        organizationId: claims.org,
        membershipId: claims.mid,
        sessionId: claims.sid,
        email: user.email,
        displayName: user.displayName,
        roles,
      };
    });
  }
}
