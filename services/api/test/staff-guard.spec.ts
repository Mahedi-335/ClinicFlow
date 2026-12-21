import { describe, expect, it } from "vitest";
import {
  inviteUserSchema,
  roleAssignmentSchema,
  type InviteUserInput,
  type RoleAssignmentInput,
  type StaffAssignableRole,
} from "@clinicflow/shared";
import { AuthService, type Principal, type SessionTokens } from "../src/auth/auth.service";
import { verifyAccessToken } from "../src/auth/crypto";
import type { EmailProvider } from "../src/auth/email";
import { MemoryAuthStore } from "../src/auth/memory-store";

/**
 * Staff guard hardening: direct service/API calls must not grant
 * owner/patient roles, change your own roles/status, or remove the
 * last active organization owner. The request schemas reject
 * owner/patient too; the service checks are exercised with inputs
 * cast past the schema types, as a caller bypassing validation
 * would send them.
 */

class FakeEmail implements EmailProvider {
  invites: Array<{ email: string; organizationName: string; token: string }> = [];
  async sendPasswordReset(): Promise<void> {}
  async sendInvitation(email: string, organizationName: string, token: string): Promise<void> {
    this.invites.push({ email, organizationName, token });
  }
}

interface Harness {
  store: MemoryAuthStore;
  email: FakeEmail;
  auth: AuthService;
  owner: Principal;
  ownerTokens: SessionTokens;
}

async function principalOf(auth: AuthService, tokens: SessionTokens): Promise<Principal> {
  const claims = verifyAccessToken(tokens.accessToken);
  if (!claims) throw new Error("access token did not verify");
  const principal = await auth.resolvePrincipal(claims);
  if (!principal) throw new Error("principal did not resolve");
  return principal;
}

async function setup(): Promise<Harness> {
  const store = new MemoryAuthStore();
  const email = new FakeEmail();
  const auth = new AuthService(store, email);
  const ownerTokens = await auth.registerOrganization({
    organizationName: "Sunrise Clinic",
    organizationSlug: "sunrise",
    timezone: "Asia/Dhaka",
    defaultCurrency: "BDT",
    defaultLocale: "en",
    ownerDisplayName: "Owner One",
    ownerEmail: "owner@example.com",
    ownerPassword: "correct-horse-10",
    facility: { name: "Main Chamber", code: "MAIN", type: "single_doctor_chamber" },
  });
  const owner = await principalOf(auth, ownerTokens);
  return { store, email, auth, owner, ownerTokens };
}

/** Invite + accept a staff member; returns their principal/tokens. */
async function addStaff(
  h: Harness,
  email: string,
  role: StaffAssignableRole,
  facilityId: string | null = null,
): Promise<{ principal: Principal; tokens: SessionTokens; membershipId: string }> {
  const invite = await h.auth.inviteUser(h.owner, {
    email,
    displayName: email.split("@")[0],
    role,
    facilityId,
  });
  const token = h.email.invites[h.email.invites.length - 1].token;
  const tokens = await h.auth.acceptInvitation(token, "staff-password-1");
  return {
    principal: await principalOf(h.auth, tokens),
    tokens,
    membershipId: invite.membershipId,
  };
}

/** Seed a second owner directly in the store, the way registration
 *  creates the first: staff management itself can never grant it. */
async function seedSecondOwner(h: Harness, email: string): Promise<{ membershipId: string }> {
  const staff = await addStaff(h, email, "clinic_administrator");
  await h.store.withTenant(h.owner.organizationId, (tx) =>
    tx.replaceMembershipRoles(h.owner.organizationId, staff.membershipId, [
      { role: "organization_owner", facilityId: null },
    ]),
  );
  return { membershipId: staff.membershipId };
}

async function rolesOf(h: Harness, membershipId: string): Promise<string[]> {
  const members = await h.auth.listMembers(h.owner);
  return members.find((m) => m.membershipId === membershipId)?.roles.map((r) => r.role) ?? [];
}

async function statusOf(h: Harness, membershipId: string): Promise<string | undefined> {
  const members = await h.auth.listMembers(h.owner);
  return members.find((m) => m.membershipId === membershipId)?.status;
}

const inviteAs = (role: string): InviteUserInput =>
  ({
    email: "sneaky@example.com",
    displayName: "Sneaky",
    role,
    facilityId: null,
  }) as unknown as InviteUserInput;

const assignAs = (roles: string[]): RoleAssignmentInput =>
  ({
    assignments: roles.map((role) => ({ role, facilityId: null })),
  }) as unknown as RoleAssignmentInput;

describe("owner/patient roles cannot be granted", () => {
  it("schemas reject owner and patient on invite and role assignment", () => {
    for (const role of ["organization_owner", "patient"]) {
      expect(
        inviteUserSchema.safeParse({ email: "a@example.com", displayName: "A B", role }).success,
      ).toBe(false);
      expect(
        roleAssignmentSchema.safeParse({ assignments: [{ role, facilityId: null }] }).success,
      ).toBe(false);
    }
    expect(
      inviteUserSchema.safeParse({
        email: "a@example.com",
        displayName: "A B",
        role: "doctor",
      }).success,
    ).toBe(true);
  });

  it("invite as owner or patient is rejected and creates nothing", async () => {
    const h = await setup();
    for (const role of ["organization_owner", "patient"]) {
      await expect(h.auth.inviteUser(h.owner, inviteAs(role))).rejects.toMatchObject({
        statusCode: 403,
      });
    }
    expect(h.email.invites).toHaveLength(0);
    await expect(h.store.findUserByEmail("sneaky@example.com")).resolves.toBeNull();
    expect(await h.auth.listMembers(h.owner)).toHaveLength(1);
  });

  it("administrator cannot invite a new owner either", async () => {
    const h = await setup();
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    await expect(
      h.auth.inviteUser(admin.principal, inviteAs("organization_owner")),
    ).rejects.toMatchObject({ statusCode: 403 });
    expect(await h.auth.listMembers(h.owner)).toHaveLength(2);
  });

  it("role assignment granting owner or patient is rejected, roles unchanged", async () => {
    const h = await setup();
    const nurse = await addStaff(h, "nurse@example.com", "nurse");
    for (const roles of [["organization_owner"], ["patient"], ["doctor", "patient"]]) {
      await expect(
        h.auth.assignRoles(h.owner, nurse.membershipId, assignAs(roles)),
      ).rejects.toMatchObject({ statusCode: 403 });
      expect(await rolesOf(h, nurse.membershipId)).toEqual(["nurse"]);
    }
  });

  it("normal invite and role change still work, including facility scope", async () => {
    const h = await setup();
    const facilities = await h.store.withTenant(h.owner.organizationId, (tx) =>
      tx.listFacilities(h.owner.organizationId),
    );
    const doctor = await addStaff(h, "doctor@example.com", "doctor", facilities[0].id);
    expect(doctor.principal.roles).toEqual([
      expect.objectContaining({ role: "doctor", facilityId: facilities[0].id }),
    ]);
    const roles = await h.auth.assignRoles(h.owner, doctor.membershipId, {
      assignments: [
        { role: "medical_director", facilityId: null },
        { role: "doctor", facilityId: facilities[0].id },
      ],
    });
    expect(roles.map((r) => r.role)).toEqual(["medical_director", "doctor"]);
  });
});

describe("you cannot strip or change your own access", () => {
  it("owner cannot strip own roles via role assignment", async () => {
    const h = await setup();
    await expect(
      h.auth.assignRoles(h.owner, h.owner.membershipId, {
        assignments: [{ role: "clinic_administrator", facilityId: null }],
      }),
    ).rejects.toMatchObject({ statusCode: 409 });
    expect(await rolesOf(h, h.owner.membershipId)).toEqual(["organization_owner"]);
  });

  it("administrator cannot strip or add to their own roles", async () => {
    const h = await setup();
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    // Strip down to receptionist.
    await expect(
      h.auth.assignRoles(admin.principal, admin.membershipId, {
        assignments: [{ role: "receptionist", facilityId: null }],
      }),
    ).rejects.toMatchObject({ statusCode: 409 });
    // Keep admin and self-grant a clinical role (separation break).
    await expect(
      h.auth.assignRoles(admin.principal, admin.membershipId, {
        assignments: [
          { role: "clinic_administrator", facilityId: null },
          { role: "medical_director", facilityId: null },
        ],
      }),
    ).rejects.toMatchObject({ statusCode: 409 });
    expect(await rolesOf(h, admin.membershipId)).toEqual(["clinic_administrator"]);
  });

  it("self-suspend and self-revoke are rejected for owner and admin", async () => {
    const h = await setup();
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    for (const actor of [h.owner, admin.principal]) {
      for (const status of ["suspended", "revoked"] as const) {
        await expect(
          h.auth.setMembershipStatus(actor, actor.membershipId, status),
        ).rejects.toMatchObject({ statusCode: 409 });
      }
      expect(await statusOf(h, actor.membershipId)).toBe("active");
    }
  });
});

describe("last active owner protection", () => {
  it("administrator cannot suspend, revoke or demote the sole owner", async () => {
    const h = await setup();
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    await expect(
      h.auth.setMembershipStatus(admin.principal, h.owner.membershipId, "suspended"),
    ).rejects.toMatchObject({ statusCode: 409 });
    await expect(
      h.auth.setMembershipStatus(admin.principal, h.owner.membershipId, "revoked"),
    ).rejects.toMatchObject({ statusCode: 409 });
    await expect(
      h.auth.assignRoles(admin.principal, h.owner.membershipId, {
        assignments: [{ role: "receptionist", facilityId: null }],
      }),
    ).rejects.toMatchObject({ statusCode: 409 });
    expect(await statusOf(h, h.owner.membershipId)).toBe("active");
    expect(await rolesOf(h, h.owner.membershipId)).toEqual(["organization_owner"]);
    // Owner session was not revoked by the failed attempts.
    await expect(principalOf(h.auth, h.ownerTokens)).resolves.toBeTruthy();
  });

  it("a suspended second owner does not count as an active owner", async () => {
    const h = await setup();
    const second = await seedSecondOwner(h, "owner2@example.com");
    await h.auth.setMembershipStatus(h.owner, second.membershipId, "suspended");
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    await expect(
      h.auth.setMembershipStatus(admin.principal, h.owner.membershipId, "suspended"),
    ).rejects.toMatchObject({ statusCode: 409 });
    expect(await statusOf(h, h.owner.membershipId)).toBe("active");
  });

  it("a facility-scoped owner grant does not count as an active owner", async () => {
    const h = await setup();
    const facilities = await h.store.withTenant(h.owner.organizationId, (tx) =>
      tx.listFacilities(h.owner.organizationId),
    );
    const scoped = await addStaff(h, "scoped@example.com", "clinic_administrator");
    await h.store.withTenant(h.owner.organizationId, (tx) =>
      tx.replaceMembershipRoles(h.owner.organizationId, scoped.membershipId, [
        { role: "organization_owner", facilityId: facilities[0].id },
      ]),
    );
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    await expect(
      h.auth.assignRoles(admin.principal, h.owner.membershipId, {
        assignments: [{ role: "auditor", facilityId: null }],
      }),
    ).rejects.toMatchObject({ statusCode: 409 });
    expect(await rolesOf(h, h.owner.membershipId)).toEqual(["organization_owner"]);
  });

  it("with two active owners, suspending one works and the survivor is then protected", async () => {
    const h = await setup();
    const second = await seedSecondOwner(h, "owner2@example.com");
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    const suspended = await h.auth.setMembershipStatus(
      admin.principal,
      second.membershipId,
      "suspended",
    );
    expect(suspended.status).toBe("suspended");
    // Now the first owner is the last active one again.
    await expect(
      h.auth.setMembershipStatus(admin.principal, h.owner.membershipId, "revoked"),
    ).rejects.toMatchObject({ statusCode: 409 });
    expect(await statusOf(h, h.owner.membershipId)).toBe("active");
  });

  it("with two active owners, demoting or revoking one works", async () => {
    const h = await setup();
    const second = await seedSecondOwner(h, "owner2@example.com");
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    const roles = await h.auth.assignRoles(admin.principal, second.membershipId, {
      assignments: [{ role: "clinic_administrator", facilityId: null }],
    });
    expect(roles.map((r) => r.role)).toEqual(["clinic_administrator"]);

    const third = await seedSecondOwner(h, "owner3@example.com");
    const revoked = await h.auth.setMembershipStatus(
      admin.principal,
      third.membershipId,
      "revoked",
    );
    expect(revoked.status).toBe("revoked");
    expect(await statusOf(h, h.owner.membershipId)).toBe("active");
  });

  it("normal suspend/reactivate of non-owner staff still works", async () => {
    const h = await setup();
    const admin = await addStaff(h, "admin@example.com", "clinic_administrator");
    const nurse = await addStaff(h, "nurse@example.com", "nurse");
    await h.auth.setMembershipStatus(admin.principal, nurse.membershipId, "suspended");
    expect(await statusOf(h, nurse.membershipId)).toBe("suspended");
    await h.auth.setMembershipStatus(admin.principal, nurse.membershipId, "active");
    expect(await statusOf(h, nurse.membershipId)).toBe("active");
  });
});
