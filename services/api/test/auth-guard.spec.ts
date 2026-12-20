import type { ExecutionContext } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { describe, expect, it } from "vitest";
import { AuthGuard, REQUIRE_PERMISSION } from "../src/auth/auth.guard";
import { AuthService } from "../src/auth/auth.service";
import type { EmailProvider } from "../src/auth/email";
import { MemoryAuthStore } from "../src/auth/memory-store";

const email: EmailProvider = {
  sendPasswordReset: async () => undefined,
  sendInvitation: async () => undefined,
};

function fakeContext(
  request: Record<string, unknown>,
  requirement?: { permission: string; facilityFrom?: string; facilityOptional?: boolean },
): ExecutionContext {
  const handler = (): void => undefined;
  if (requirement) {
    Reflect.defineMetadata(REQUIRE_PERMISSION, requirement, handler);
  }
  return {
    switchToHttp: () => ({ getRequest: () => request }),
    getHandler: () => handler,
    getClass: () => class {},
  } as unknown as ExecutionContext;
}

async function setup(): Promise<{ guard: AuthGuard; accessToken: string }> {
  const auth = new AuthService(new MemoryAuthStore(), email);
  const tokens = await auth.registerOrganization({
    organizationName: "Guard Clinic",
    organizationSlug: "guard-clinic",
    timezone: "Asia/Dhaka",
    defaultCurrency: "BDT",
    defaultLocale: "en",
    ownerDisplayName: "Owner",
    ownerEmail: "owner@guard.example.com",
    ownerPassword: "correct-horse-10",
  });
  return { guard: new AuthGuard(auth, new Reflector()), accessToken: tokens.accessToken };
}

describe("AuthGuard", () => {
  it("denies requests without a bearer token", async () => {
    const { guard } = await setup();
    await expect(guard.canActivate(fakeContext({ headers: {} }))).rejects.toMatchObject({
      status: 401,
    });
  });

  it("denies forged tokens", async () => {
    const { guard } = await setup();
    await expect(
      guard.canActivate(fakeContext({ headers: { authorization: "Bearer forged.token.value" } })),
    ).rejects.toMatchObject({ status: 401 });
  });

  it("allows the owner on a permission route and attaches the principal", async () => {
    const { guard, accessToken } = await setup();
    const request: Record<string, unknown> = {
      headers: { authorization: `Bearer ${accessToken}` },
      params: {},
      query: {},
      body: {},
    };
    await expect(
      guard.canActivate(fakeContext(request, { permission: "organization.manage" })),
    ).resolves.toBe(true);
    expect(request.principal).toMatchObject({ email: "owner@guard.example.com" });
  });

  it("denies a permission the principal does not hold", async () => {
    const store = new MemoryAuthStore();
    const invites: string[] = [];
    const capturingEmail: EmailProvider = {
      sendPasswordReset: async () => undefined,
      sendInvitation: async (_email, _org, token) => {
        invites.push(token);
      },
    };
    const auth = new AuthService(store, capturingEmail);
    const ownerTokens = await auth.registerOrganization({
      organizationName: "Guard Clinic",
      organizationSlug: "guard-clinic",
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Owner",
      ownerEmail: "owner@guard.example.com",
      ownerPassword: "correct-horse-10",
    });
    const { verifyAccessToken } = await import("../src/auth/crypto");
    const owner = await auth.resolvePrincipal(verifyAccessToken(ownerTokens.accessToken)!);
    await auth.inviteUser(owner!, {
      email: "reception@guard.example.com",
      displayName: "Receptionist",
      role: "receptionist",
      facilityId: null,
    });
    const receptionTokens = await auth.acceptInvitation(invites[0], "reception-password-1");
    const guard = new AuthGuard(auth, new Reflector());
    const request: Record<string, unknown> = {
      headers: { authorization: `Bearer ${receptionTokens.accessToken}` },
      params: {},
      query: {},
      body: {},
    };
    // Receptionist must never reach billing or clinical records.
    await expect(
      guard.canActivate(fakeContext(request, { permission: "billing.create" })),
    ).rejects.toMatchObject({ status: 403 });
    await expect(
      guard.canActivate(fakeContext(request, { permission: "encounters.read" })),
    ).rejects.toMatchObject({ status: 403 });
    await expect(
      guard.canActivate(fakeContext(request, { permission: "queue.manage" })),
    ).resolves.toBe(true);
  });

  it("denies facility-scoped routes without facility context", async () => {
    const { guard, accessToken } = await setup();
    const request: Record<string, unknown> = {
      headers: { authorization: `Bearer ${accessToken}` },
      params: {},
      query: {},
      body: {},
    };
    await expect(
      guard.canActivate(
        fakeContext(request, {
          permission: "facility.manage",
          facilityFrom: "body.facilityId",
        }),
      ),
    ).rejects.toMatchObject({ status: 403 });
  });

  it("lets a facility-scoped receptionist register/search patients for their own facility only", async () => {
    const store = new MemoryAuthStore();
    const invites: string[] = [];
    const capturingEmail: EmailProvider = {
      sendPasswordReset: async () => undefined,
      sendInvitation: async (_email, _org, token) => {
        invites.push(token);
      },
    };
    const auth = new AuthService(store, capturingEmail);
    const ownerTokens = await auth.registerOrganization({
      organizationName: "Guard Clinic",
      organizationSlug: "guard-clinic",
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Owner",
      ownerEmail: "owner@guard.example.com",
      ownerPassword: "correct-horse-10",
      facility: { name: "Main Chamber", code: "MAIN", type: "single_doctor_chamber" },
    });
    const { verifyAccessToken } = await import("../src/auth/crypto");
    const owner = await auth.resolvePrincipal(verifyAccessToken(ownerTokens.accessToken)!);
    // Invite validation requires a real facility of the organization.
    const facilities = await store.withTenant(owner!.organizationId, (tx) =>
      tx.listFacilities(owner!.organizationId),
    );
    const facilityA = facilities[0].id;
    const facilityB = "22222222-2222-4222-8222-222222222222";
    await auth.inviteUser(owner!, {
      email: "reception@guard.example.com",
      displayName: "Receptionist",
      role: "receptionist",
      facilityId: facilityA,
    });
    const receptionTokens = await auth.acceptInvitation(invites[0], "reception-password-1");
    const guard = new AuthGuard(auth, new Reflector());
    const request = (body: Record<string, unknown> = {}, query: Record<string, unknown> = {}) => ({
      headers: { authorization: `Bearer ${receptionTokens.accessToken}` },
      params: {},
      query,
      body,
    });
    const createPatient = {
      permission: "patients.create",
      facilityFrom: "body.facilityId",
      facilityOptional: true,
    };
    const searchPatients = {
      permission: "patients.read",
      facilityFrom: "query.facilityId",
      facilityOptional: true,
    };
    // Own facility, named explicitly.
    const ownRequest = request({ facilityId: facilityA });
    await expect(guard.canActivate(fakeContext(ownRequest, createPatient))).resolves.toBe(true);
    expect(ownRequest).toMatchObject({ facilityId: facilityA });
    await expect(
      guard.canActivate(fakeContext(request({}, { facilityId: facilityA }), searchPatients)),
    ).resolves.toBe(true);
    // No facility named: single-facility grant implies its facility.
    const impliedRequest = request();
    await expect(guard.canActivate(fakeContext(impliedRequest, createPatient))).resolves.toBe(true);
    expect(impliedRequest).toMatchObject({ facilityId: facilityA });
    // Another facility is never satisfied by this grant.
    await expect(
      guard.canActivate(fakeContext(request({ facilityId: facilityB }), createPatient)),
    ).rejects.toMatchObject({ status: 403 });
    await expect(
      guard.canActivate(fakeContext(request({}, { facilityId: facilityB }), searchPatients)),
    ).rejects.toMatchObject({ status: 403 });
    // Separations preserved: no billing, no clinical, even implied.
    await expect(
      guard.canActivate(
        fakeContext(request({ facilityId: facilityA }), {
          permission: "billing.create",
          facilityFrom: "body.facilityId",
          facilityOptional: true,
        }),
      ),
    ).rejects.toMatchObject({ status: 403 });
    await expect(
      guard.canActivate(
        fakeContext(request(), {
          permission: "encounters.read",
          facilityFrom: "query.facilityId",
          facilityOptional: true,
        }),
      ),
    ).rejects.toMatchObject({ status: 403 });
    // Org-wide-only routes stay org-wide-only for scoped staff.
    await expect(
      guard.canActivate(fakeContext(request(), { permission: "users.manage" })),
    ).rejects.toMatchObject({ status: 403 });
  });

  it("requires explicit facility context when scoped to two facilities", async () => {
    const { resolvePermissionScope } = await import("../src/auth/auth.service");
    const facilityA = "11111111-1111-4111-8111-111111111111";
    const facilityB = "22222222-2222-4222-8222-222222222222";
    const principal = {
      userId: "u1",
      organizationId: "o1",
      membershipId: "m1",
      sessionId: "s1",
      email: "r@example.com",
      displayName: "R",
      roles: [
        {
          role: "receptionist" as const,
          facilityId: facilityA,
          permissions: ["patients.create" as const],
        },
        {
          role: "receptionist" as const,
          facilityId: facilityB,
          permissions: ["patients.create" as const],
        },
      ],
    };
    expect(resolvePermissionScope(principal, "patients.create")).toEqual({
      allowed: false,
      reason: "facility-context-required",
    });
    expect(resolvePermissionScope(principal, "patients.create", facilityB)).toEqual({
      allowed: true,
      facilityId: facilityB,
    });
    expect(resolvePermissionScope(principal, "billing.create", facilityA)).toEqual({
      allowed: false,
      reason: "missing-permission",
    });
  });
});
