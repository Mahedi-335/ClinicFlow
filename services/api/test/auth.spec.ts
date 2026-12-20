import { describe, expect, it } from "vitest";
import {
  AuthError,
  AuthService,
  principalHasPermission,
  type Principal,
  type SessionTokens,
} from "../src/auth/auth.service";
import {
  hashPassword,
  newTotpSecret,
  totpCode,
  verifyAccessToken,
  verifyPassword,
  verifyTotp,
} from "../src/auth/crypto";
import type { EmailProvider } from "../src/auth/email";
import { MemoryAuthStore } from "../src/auth/memory-store";

class FakeEmail implements EmailProvider {
  resets: Array<{ email: string; token: string }> = [];
  invites: Array<{ email: string; organizationName: string; token: string }> = [];
  async sendPasswordReset(email: string, token: string): Promise<void> {
    this.resets.push({ email, token });
  }
  async sendInvitation(email: string, organizationName: string, token: string): Promise<void> {
    this.invites.push({ email, organizationName, token });
  }
}

function setup(): { store: MemoryAuthStore; email: FakeEmail; auth: AuthService } {
  const store = new MemoryAuthStore();
  const email = new FakeEmail();
  return { store, email, auth: new AuthService(store, email) };
}

async function registerOwner(auth: AuthService): Promise<SessionTokens> {
  return auth.registerOrganization({
    organizationName: "Sunrise Clinic",
    organizationSlug: "sunrise",
    timezone: "Asia/Dhaka",
    defaultCurrency: "BDT",
    defaultLocale: "en",
    ownerDisplayName: "Owner One",
    ownerEmail: "owner@example.com",
    ownerPassword: "correct-horse-10",
    facility: {
      name: "Main Chamber",
      code: "MAIN",
      type: "single_doctor_chamber",
    },
  });
}

async function principalOf(auth: AuthService, tokens: SessionTokens): Promise<Principal> {
  const claims = verifyAccessToken(tokens.accessToken);
  if (!claims) throw new Error("access token did not verify");
  const principal = await auth.resolvePrincipal(claims);
  if (!principal) throw new Error("principal did not resolve");
  return principal;
}

describe("auth crypto", () => {
  it("hashes passwords with Argon2id and verifies them", async () => {
    const hash = await hashPassword("correct-horse-10");
    expect(hash).toContain("$argon2id$");
    await expect(verifyPassword("correct-horse-10", hash)).resolves.toBe(true);
    await expect(verifyPassword("wrong-password", hash)).resolves.toBe(false);
    await expect(verifyPassword("correct-horse-10", null)).resolves.toBe(false);
  });

  it("verifies TOTP codes with one-step drift tolerance", () => {
    const secret = newTotpSecret();
    const now = Date.now();
    expect(verifyTotp(secret, totpCode(secret, now), now)).toBe(true);
    expect(verifyTotp(secret, totpCode(secret, now - 30_000), now)).toBe(true);
    expect(verifyTotp(secret, "000000", now)).toBe(totpCode(secret, now) === "000000");
    expect(verifyTotp(secret, "not-a-code", now)).toBe(false);
  });
});

describe("register, login, refresh, logout", () => {
  it("registers organization + owner with owner role and modules", async () => {
    const { auth, store } = setup();
    const tokens = await registerOwner(auth);
    expect(tokens.organization.slug).toBe("sunrise");
    expect(tokens.roles).toEqual([
      expect.objectContaining({ role: "organization_owner", facilityId: null }),
    ]);
    expect(tokens.roles[0].permissions).toContain("organization.manage");
    const principal = await principalOf(auth, tokens);
    const modules = await auth.listModules(principal);
    expect(modules).toHaveLength(8);
    expect(modules.every((m) => m.enabled)).toBe(true);
    const actions = await store.listAuditActions(tokens.organization.id);
    expect(actions).toContain("organization.registered");
  });

  it("rejects duplicate slug and duplicate email", async () => {
    const { auth } = setup();
    await registerOwner(auth);
    await expect(registerOwner(auth)).rejects.toMatchObject({ statusCode: 409 });
  });

  it("logs in with organization slug and rejects wrong password", async () => {
    const { auth } = setup();
    await registerOwner(auth);
    const tokens = await auth.login({
      organizationSlug: "sunrise",
      email: "owner@example.com",
      password: "correct-horse-10",
    });
    expect("accessToken" in tokens).toBe(true);
    await expect(
      auth.login({
        organizationSlug: "sunrise",
        email: "owner@example.com",
        password: "wrong-password",
      }),
    ).rejects.toMatchObject({ statusCode: 401 });
    await expect(
      auth.login({
        organizationSlug: "other-clinic",
        email: "owner@example.com",
        password: "correct-horse-10",
      }),
    ).rejects.toMatchObject({ statusCode: 401 });
  });

  it("rotates refresh tokens and revokes the family on reuse", async () => {
    const { auth, store } = setup();
    const first = await registerOwner(auth);
    const second = await auth.refresh(first.refreshToken);
    expect(second.refreshToken).not.toBe(first.refreshToken);
    // Reusing the rotated token is treated as theft.
    await expect(auth.refresh(first.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });
    // The whole family is revoked, including the newest token.
    await expect(auth.refresh(second.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });
    const actions = await store.listAuditActions(first.organization.id);
    expect(actions).toContain("auth.refresh");
    expect(actions).toContain("auth.refresh_reuse_detected");
  });

  it("logout revokes the session and the access token stops resolving", async () => {
    const { auth } = setup();
    const tokens = await registerOwner(auth);
    await auth.logout(tokens.refreshToken);
    await expect(auth.refresh(tokens.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });
    const claims = verifyAccessToken(tokens.accessToken);
    await expect(auth.resolvePrincipal(claims!)).resolves.toBeNull();
  });
});

describe("password reset", () => {
  it("resets via single-use token and revokes all sessions", async () => {
    const { auth, email } = setup();
    const tokens = await registerOwner(auth);
    await auth.requestPasswordReset("owner@example.com");
    await auth.requestPasswordReset("nobody@example.com"); // no leak, no mail
    expect(email.resets).toHaveLength(1);
    await auth.confirmPasswordReset(email.resets[0].token, "new-password-99");
    await expect(
      auth.confirmPasswordReset(email.resets[0].token, "another-password-1"),
    ).rejects.toMatchObject({ statusCode: 401 });
    await expect(auth.refresh(tokens.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });
    const relogin = await auth.login({
      organizationSlug: "sunrise",
      email: "owner@example.com",
      password: "new-password-99",
    });
    expect("accessToken" in relogin).toBe(true);
  });
});

describe("invitation, suspension, roles", () => {
  it("invites, activates, then suspension revokes access immediately", async () => {
    const { auth, email, store } = setup();
    const ownerTokens = await registerOwner(auth);
    const owner = await principalOf(auth, ownerTokens);
    const invite = await auth.inviteUser(owner, {
      email: "doctor@example.com",
      displayName: "Doctor Two",
      role: "doctor",
      facilityId: null,
    });
    expect(email.invites).toHaveLength(1);
    const doctorTokens = await auth.acceptInvitation(email.invites[0].token, "doctor-password-1");
    expect(doctorTokens.roles[0].role).toBe("doctor");
    const doctor = await principalOf(auth, doctorTokens);
    // Sensitive separation: doctor has no billing/refund permission.
    expect(principalHasPermission(doctor, "billing.create")).toBe(false);
    expect(principalHasPermission(doctor, "encounters.create")).toBe(true);

    await auth.setMembershipStatus(owner, invite.membershipId, "suspended");
    await expect(auth.refresh(doctorTokens.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });
    const claims = verifyAccessToken(doctorTokens.accessToken);
    await expect(auth.resolvePrincipal(claims!)).resolves.toBeNull();
    await expect(
      auth.login({
        organizationSlug: "sunrise",
        email: "doctor@example.com",
        password: "doctor-password-1",
      }),
    ).rejects.toMatchObject({ statusCode: 403 });

    await auth.setMembershipStatus(owner, invite.membershipId, "active");
    const relogin = await auth.login({
      organizationSlug: "sunrise",
      email: "doctor@example.com",
      password: "doctor-password-1",
    });
    expect("accessToken" in relogin).toBe(true);
    const actions = await store.listAuditActions(ownerTokens.organization.id);
    expect(actions).toContain("user.invited");
    expect(actions).toContain("user.invitation_accepted");
    expect(actions).toContain("user.suspended");
    expect(actions).toContain("user.reactivated");
  });

  it("facility-scoped role only grants permission for that facility", async () => {
    const { auth, email, store } = setup();
    const ownerTokens = await registerOwner(auth);
    const owner = await principalOf(auth, ownerTokens);
    const facilities = await store.withTenant(owner.organizationId, (tx) =>
      tx.listFacilities(owner.organizationId),
    );
    const facilityId = facilities[0].id;
    const invite = await auth.inviteUser(owner, {
      email: "admin@example.com",
      displayName: "Admin Three",
      role: "clinic_administrator",
      facilityId,
    });
    const adminTokens = await auth.acceptInvitation(email.invites[0].token, "admin-password-1");
    const admin = await principalOf(auth, adminTokens);
    expect(principalHasPermission(admin, "facility.manage", facilityId)).toBe(true);
    expect(
      principalHasPermission(admin, "facility.manage", "99999999-9999-4999-8999-999999999999"),
    ).toBe(false);
    // Org-wide route (no facility context) is denied for scoped grant.
    expect(principalHasPermission(admin, "facility.manage")).toBe(false);

    const roles = await auth.assignRoles(owner, invite.membershipId, {
      assignments: [{ role: "receptionist", facilityId: null }],
    });
    expect(roles[0].role).toBe("receptionist");
    expect(roles[0].permissions).not.toContain("encounters.read");
  });

  it("invite rejects a bogus or other-organization facility id", async () => {
    const { auth, email, store } = setup();
    const ownerTokens = await registerOwner(auth);
    const owner = await principalOf(auth, ownerTokens);
    // Bogus facility id: 400, and nothing is created or emailed.
    await expect(
      auth.inviteUser(owner, {
        email: "bogus@example.com",
        displayName: "Bogus Facility",
        role: "receptionist",
        facilityId: "99999999-9999-4999-8999-999999999999",
      }),
    ).rejects.toMatchObject({ statusCode: 400 });
    expect(email.invites).toHaveLength(0);
    await expect(store.findUserByEmail("bogus@example.com")).resolves.toBeNull();

    // A real facility of another organization is equally rejected.
    const otherTokens = await auth.registerOrganization({
      organizationName: "Other Clinic",
      organizationSlug: "other-clinic",
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Other Owner",
      ownerEmail: "other-owner@example.com",
      ownerPassword: "correct-horse-10",
      facility: { name: "Other Chamber", code: "OTHER", type: "single_doctor_chamber" },
    });
    const otherFacilities = await store.withTenant(otherTokens.organization.id, (tx) =>
      tx.listFacilities(otherTokens.organization.id),
    );
    await expect(
      auth.inviteUser(owner, {
        email: "cross@example.com",
        displayName: "Cross Org",
        role: "receptionist",
        facilityId: otherFacilities[0].id,
      }),
    ).rejects.toMatchObject({ statusCode: 400 });
    expect(email.invites).toHaveLength(0);

    // Org-wide invite (no facility) still works.
    const invite = await auth.inviteUser(owner, {
      email: "orgwide@example.com",
      displayName: "Org Wide",
      role: "receptionist",
      facilityId: null,
    });
    expect(invite.status).toBe("invited");
    expect(email.invites).toHaveLength(1);
  });

  it("owner cannot suspend their own membership", async () => {
    const { auth } = setup();
    const ownerTokens = await registerOwner(auth);
    const owner = await principalOf(auth, ownerTokens);
    await expect(
      auth.setMembershipStatus(owner, owner.membershipId, "suspended"),
    ).rejects.toBeInstanceOf(AuthError);
  });
});

describe("TOTP MFA", () => {
  it("enrols, challenges at login, verifies, and accepts recovery code once", async () => {
    const { auth } = setup();
    const tokens = await registerOwner(auth);
    const owner = await principalOf(auth, tokens);
    const enrolment = await auth.enrolMfa(owner);
    const { recoveryCodes } = await auth.confirmMfa(owner, totpCode(enrolment.secret));
    expect(recoveryCodes).toHaveLength(8);

    const login = await auth.login({
      organizationSlug: "sunrise",
      email: "owner@example.com",
      password: "correct-horse-10",
    });
    expect("mfaRequired" in login && login.mfaRequired).toBe(true);
    if (!("mfaRequired" in login)) throw new Error("expected MFA challenge");
    await expect(auth.verifyMfaChallenge(login.challengeToken, "000000")).rejects.toMatchObject({
      statusCode: 401,
    });
    const verified = await auth.verifyMfaChallenge(
      login.challengeToken,
      totpCode(enrolment.secret),
    );
    expect(verified.accessToken).toBeTruthy();

    const secondLogin = await auth.login({
      organizationSlug: "sunrise",
      email: "owner@example.com",
      password: "correct-horse-10",
    });
    if (!("mfaRequired" in secondLogin)) throw new Error("expected MFA challenge");
    const recovered = await auth.verifyMfaChallenge(secondLogin.challengeToken, recoveryCodes[0]);
    expect(recovered.accessToken).toBeTruthy();

    const thirdLogin = await auth.login({
      organizationSlug: "sunrise",
      email: "owner@example.com",
      password: "correct-horse-10",
    });
    if (!("mfaRequired" in thirdLogin)) throw new Error("expected MFA challenge");
    await expect(
      auth.verifyMfaChallenge(thirdLogin.challengeToken, recoveryCodes[0]),
    ).rejects.toMatchObject({ statusCode: 401 });
  });
});

describe("modules", () => {
  it("toggles a module and audits it", async () => {
    const { auth, store } = setup();
    const tokens = await registerOwner(auth);
    const owner = await principalOf(auth, tokens);
    await auth.setModule(owner, "billing", false);
    const modules = await auth.listModules(owner);
    expect(modules.find((m) => m.moduleCode === "billing")?.enabled).toBe(false);
    expect(modules.find((m) => m.moduleCode === "queue")?.enabled).toBe(true);
    const actions = await store.listAuditActions(tokens.organization.id);
    expect(actions).toContain("module.disabled");
  });
});
