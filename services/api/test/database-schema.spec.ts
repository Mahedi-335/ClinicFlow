import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { GLOBAL_TABLES, TENANT_TABLES } from "../src/db/schema";
import { applyTenantContext, assertUuid, type QueryableClient } from "../src/db/tenant-context";

const migrationsDir = path.join(__dirname, "..", "src", "db", "migrations");
const coreSql = [
  "0001_core_schema.sql",
  "0003_auth_sessions.sql",
  "0004_patients_practitioners.sql",
  "0005_appointments_queue.sql",
  "0006_consultation_prescription_diagnostics.sql",
  "0007_billing_notifications_reports.sql",
  "0008_notification_read_state.sql",
]
  .map((f) => readFileSync(path.join(migrationsDir, f), "utf8"))
  .join("\n");
const rlsSql = [
  "0002_row_level_security.sql",
  "0003_auth_sessions.sql",
  "0004_patients_practitioners.sql",
  "0005_appointments_queue.sql",
  "0006_consultation_prescription_diagnostics.sql",
  "0007_billing_notifications_reports.sql",
  "0008_notification_read_state.sql",
]
  .map((f) => readFileSync(path.join(migrationsDir, f), "utf8"))
  .join("\n");

describe("database schema migration", () => {
  it("creates every tenant and global table", () => {
    for (const table of [...TENANT_TABLES, ...GLOBAL_TABLES]) {
      expect(coreSql).toContain(`CREATE TABLE ${table} (`);
    }
  });

  it("gives every tenant table organization scoping", () => {
    // organizations is scoped by its own id; roles/role_permissions
    // allow NULL organization_id for system rows.
    for (const table of TENANT_TABLES) {
      if (table === "organizations") continue;
      const block = coreSql.split(`CREATE TABLE ${table} (`)[1];
      expect(block, table).toBeDefined();
      expect(block.split(");")[0], table).toContain("organization_id");
    }
  });

  it("adds notification read state columns", () => {
    expect(coreSql).toContain("ADD COLUMN read_at timestamptz");
    expect(coreSql).toContain("ADD COLUMN read_by_user_id uuid");
  });

  it("uses integer minor units for money, never float columns", () => {
    expect(coreSql).not.toMatch(/\b(real|double precision|float|numeric)\b/i);
    expect(coreSql).toContain("total_minor bigint");
    expect(coreSql).toContain("amount_minor bigint");
  });

  it("enforces appointment overlap and queue token uniqueness in SQL", () => {
    expect(coreSql).toContain("appointments_practitioner_no_overlap");
    expect(coreSql).toContain("EXCLUDE USING gist");
    expect(coreSql).toContain("queue_entries_token_unique");
  });
});

describe("row-level security migration", () => {
  it("enables and forces RLS with a policy on every tenant table", () => {
    for (const table of TENANT_TABLES) {
      expect(rlsSql).toContain(`ALTER TABLE ${table} ENABLE ROW LEVEL SECURITY;`);
      expect(rlsSql).toContain(`ALTER TABLE ${table} FORCE ROW LEVEL SECURITY;`);
      expect(rlsSql).toContain(`CREATE POLICY ${table}_tenant_isolation`);
    }
  });

  it("fails closed when the tenant setting is missing", () => {
    expect(rlsSql).toContain("NULLIF(current_setting('app.organization_id', true), '')::uuid");
  });
});

describe("tenant context helper", () => {
  const organizationId = "11111111-1111-4111-8111-111111111111";

  it("sets organization, facility and user transactionally", async () => {
    const calls: Array<{ text: string; params?: unknown[] }> = [];
    const client: QueryableClient = {
      query: async (text, params) => {
        calls.push({ text, params });
        return { rows: [] };
      },
    };
    await applyTenantContext(client, {
      organizationId,
      facilityId: "22222222-2222-4222-8222-222222222222",
      userId: "33333333-3333-4333-8333-333333333333",
    });
    expect(calls).toHaveLength(3);
    expect(calls[0].text).toContain("set_config('app.organization_id'");
    expect(calls[0].text).toContain("true)");
    expect(calls[0].params).toEqual([organizationId]);
  });

  it("rejects non-UUID tenant ids before touching the database", async () => {
    const client: QueryableClient = {
      query: async () => {
        throw new Error("must not be called");
      },
    };
    await expect(applyTenantContext(client, { organizationId: "not-a-uuid" })).rejects.toThrow(
      "organizationId must be a UUID",
    );
    expect(() => assertUuid("1 OR 1=1", "organizationId")).toThrow();
  });
});
