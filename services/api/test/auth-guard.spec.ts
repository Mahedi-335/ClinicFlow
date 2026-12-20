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
  requirement?: { permission: string; facilityFrom?: string },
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
});
