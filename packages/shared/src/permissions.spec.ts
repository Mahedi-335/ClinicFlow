import { describe, expect, it } from "vitest";
import { hasPermission, PERMISSIONS, ROLE_PERMISSIONS, ROLES } from "./permissions";
import { healthResponseSchema, paginationQuerySchema } from "./types";

describe("permissions", () => {
  it("freezes a unique permission code list", () => {
    expect(new Set(PERMISSIONS).size).toBe(PERMISSIONS.length);
    expect(PERMISSIONS).toContain("queue.manage");
    expect(PERMISSIONS).toContain("prescriptions.sign");
  });

  it("keeps sensitive separations between roles", () => {
    expect(hasPermission("receptionist", "encounters.read")).toBe(false);
    expect(hasPermission("billing_officer", "encounters.read")).toBe(false);
    expect(hasPermission("diagnostic_technician", "diagnostics.result.authorize")).toBe(false);
    expect(hasPermission("doctor", "prescriptions.sign")).toBe(true);
    expect(hasPermission("auditor", "audit.read")).toBe(true);
  });

  it("defines permissions for every role", () => {
    for (const role of ROLES) {
      expect(ROLE_PERMISSIONS[role]).toBeDefined();
    }
  });
});

describe("shared schemas", () => {
  it("accepts a valid health response", () => {
    const parsed = healthResponseSchema.parse({
      status: "ok",
      service: "clinicflow-api",
      version: "0.1.0",
      timestamp: new Date().toISOString(),
      uptimeSeconds: 1,
    });
    expect(parsed.status).toBe("ok");
  });

  it("applies pagination defaults and caps page size", () => {
    expect(paginationQuerySchema.parse({})).toEqual({ page: 1, pageSize: 20 });
    expect(() => paginationQuerySchema.parse({ pageSize: 500 })).toThrow();
  });
});
