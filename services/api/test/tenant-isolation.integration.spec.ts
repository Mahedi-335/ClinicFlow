import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

/**
 * Cross-tenant isolation integration test.
 *
 * Runs only when DATABASE_URL points at a migrated PostgreSQL
 * (see README "Database"): the connection is treated as the
 * migrator, fixtures for two organizations are created, then the
 * session switches to a non-owner app role so RLS really applies.
 * Without DATABASE_URL the suite skips cleanly, so CI stays green
 * without a database service.
 */
const databaseUrl = process.env.DATABASE_URL;
const appRole = "clinicflow_app_test";

describe.skipIf(!databaseUrl)("cross-tenant isolation (RLS)", () => {
  const client = new pg.Client({ connectionString: databaseUrl });
  const orgA = randomUUID();
  const orgB = randomUUID();
  const patientA = randomUUID();
  const patientB = randomUUID();
  const suffix = randomUUID().slice(0, 8);

  beforeAll(async () => {
    await client.connect();
    await client.query(
      `INSERT INTO organizations (id, name, slug) VALUES
         ($1, 'Isolation Test A', $3), ($2, 'Isolation Test B', $4)`,
      [orgA, orgB, `iso-a-${suffix}`, `iso-b-${suffix}`],
    );
    await client.query(
      `INSERT INTO patients (id, organization_id, patient_number, full_name)
       VALUES ($1, $2, 'A-1', 'Patient A'), ($3, $4, 'B-1', 'Patient B')`,
      [patientA, orgA, patientB, orgB],
    );
    await client.query(
      `DO $$ BEGIN
         IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${appRole}') THEN
           CREATE ROLE ${appRole} NOLOGIN;
         END IF;
       END $$;`,
    );
    await client.query(
      `GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO ${appRole}`,
    );
    await client.query(`SET ROLE ${appRole}`);
  });

  afterAll(async () => {
    await client.query("RESET ROLE").catch(() => undefined);
    await client
      .query("DELETE FROM patients WHERE id IN ($1, $2)", [patientA, patientB])
      .catch(() => undefined);
    await client
      .query("DELETE FROM organizations WHERE id IN ($1, $2)", [orgA, orgB])
      .catch(() => undefined);
    await client.end();
  });

  async function asOrganization<T>(
    organizationId: string | null,
    work: () => Promise<T>,
  ): Promise<T> {
    await client.query("BEGIN");
    try {
      if (organizationId) {
        await client.query("SELECT set_config('app.organization_id', $1, true)", [organizationId]);
      }
      const result = await work();
      await client.query("COMMIT");
      return result;
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    }
  }

  it("sees only its own organization's patients", async () => {
    const seenByA = await asOrganization(orgA, async () => {
      const rows = await client.query("SELECT id FROM patients WHERE id IN ($1, $2)", [
        patientA,
        patientB,
      ]);
      return rows.rows.map((row: { id: string }) => row.id);
    });
    expect(seenByA).toEqual([patientA]);
  });

  it("sees nothing when tenant context is missing (fail closed)", async () => {
    const count = await asOrganization(null, async () => {
      const rows = await client.query(
        "SELECT count(*)::int AS count FROM patients WHERE id IN ($1, $2)",
        [patientA, patientB],
      );
      return rows.rows[0].count as number;
    });
    expect(count).toBe(0);
  });

  it("cannot insert a row for another organization", async () => {
    await expect(
      asOrganization(orgA, () =>
        client.query(
          `INSERT INTO patients (organization_id, patient_number, full_name)
           VALUES ($1, 'EVIL-1', 'Cross Tenant')`,
          [orgB],
        ),
      ),
    ).rejects.toThrow(/row-level security/i);
  });

  it("cannot reference another organization's patient via composite FK", async () => {
    // Even as migrator (RLS bypassed), the composite foreign key
    // (organization_id, patient_id) blocks cross-tenant references.
    await client.query("RESET ROLE");
    try {
      const facility = await client.query(
        `INSERT INTO facilities (organization_id, name, code, type)
         VALUES ($1, 'A Facility', $2, 'multi_doctor_clinic') RETURNING id`,
        [orgA, `fac-${suffix}`],
      );
      const practitioner = await client.query(
        `INSERT INTO practitioners (organization_id, full_name)
         VALUES ($1, 'Dr Test') RETURNING id`,
        [orgA],
      );
      await expect(
        client.query(
          `INSERT INTO appointments
             (organization_id, facility_id, patient_id, practitioner_id,
              starts_at, ends_at)
           VALUES ($1, $2, $3, $4, now(), now() + interval '15 minutes')`,
          [orgA, facility.rows[0].id, patientB, practitioner.rows[0].id],
        ),
      ).rejects.toThrow(/foreign key/i);
      await client.query("DELETE FROM practitioners WHERE id = $1", [practitioner.rows[0].id]);
      await client.query("DELETE FROM facilities WHERE id = $1", [facility.rows[0].id]);
    } finally {
      await client.query(`SET ROLE ${appRole}`);
    }
  });
});
