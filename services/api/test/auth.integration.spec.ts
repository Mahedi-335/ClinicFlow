import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { AuthService } from "../src/auth/auth.service";
import { verifyAccessToken } from "../src/auth/crypto";
import type { EmailProvider } from "../src/auth/email";
import { PgAuthStore, pgPoolAdapter } from "../src/auth/pg-store";

/**
 * Auth integration test against a real migrated + seeded PostgreSQL.
 * Runs only when DATABASE_URL is set (migrator or app role with the
 * Phase 2/3 migrations and role seed applied); skips cleanly in CI
 * without a database service.
 */
const databaseUrl = process.env.DATABASE_URL;

describe.skipIf(!databaseUrl)("auth flows (PostgreSQL)", () => {
  const pool = new pg.Pool({ connectionString: databaseUrl });
  const invites: string[] = [];
  const email: EmailProvider = {
    sendPasswordReset: async () => undefined,
    sendInvitation: async (_email, _org, token) => {
      invites.push(token);
    },
  };
  const auth = new AuthService(new PgAuthStore(pgPoolAdapter(pool)), email);
  const suffix = randomUUID().slice(0, 8);
  const slug = `auth-it-${suffix}`;

  afterAll(async () => {
    await pool.end();
  });

  it("registers, logs in, rotates refresh, invites and audits", async () => {
    const owner = await auth.registerOrganization({
      organizationName: "Integration Clinic",
      organizationSlug: slug,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Owner",
      ownerEmail: `owner-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
      facility: { name: "Main", code: "MAIN", type: "multi_doctor_clinic" },
    });
    expect(owner.roles[0].role).toBe("organization_owner");
    expect(owner.roles[0].permissions).toContain("users.manage");

    const login = await auth.login({
      organizationSlug: slug,
      email: `owner-${suffix}@example.com`,
      password: "correct-horse-10",
    });
    if (!("refreshToken" in login)) throw new Error("expected session tokens");
    const rotated = await auth.refresh(login.refreshToken);
    await expect(auth.refresh(login.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });
    await expect(auth.refresh(rotated.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });

    const principal = await auth.resolvePrincipal(verifyAccessToken(owner.accessToken)!);
    expect(principal).not.toBeNull();
    const invite = await auth.inviteUser(principal!, {
      email: `doctor-${suffix}@example.com`,
      displayName: "Doctor",
      role: "doctor",
      facilityId: null,
    });
    const doctor = await auth.acceptInvitation(invites[0], "doctor-password-1");
    expect(doctor.roles[0].role).toBe("doctor");
    await auth.setMembershipStatus(principal!, invite.membershipId, "suspended");
    await expect(auth.refresh(doctor.refreshToken)).rejects.toMatchObject({
      statusCode: 401,
    });

    const store = new PgAuthStore(pgPoolAdapter(pool));
    const actions = await store.withTenant(owner.organization.id, (tx) =>
      tx.listAuditActions(owner.organization.id),
    );
    expect(actions).toContain("organization.registered");
    expect(actions).toContain("auth.login");
    expect(actions).toContain("auth.refresh_reuse_detected");
    expect(actions).toContain("user.invited");
    expect(actions).toContain("user.suspended");
  });
});
