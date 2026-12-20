import type { Pool, PoolClient } from "pg";

/**
 * Tenant context for Row-Level Security.
 *
 * The organization id must come from the authenticated membership on
 * the server, never from a client-supplied value. It is set with
 * set_config(..., true) inside the transaction (SET LOCAL semantics),
 * so it can never leak to another request reusing the connection.
 * If it is not set, RLS policies match no rows: fail closed.
 */
export interface TenantDbContext {
  organizationId: string;
  facilityId?: string | null;
  userId?: string | null;
}

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function assertUuid(value: string, field: string): string {
  if (!UUID_PATTERN.test(value)) {
    throw new Error(`${field} must be a UUID`);
  }
  return value;
}

/** Minimal client shape so unit tests can fake it without a database. */
export interface QueryableClient {
  query: (text: string, params?: unknown[]) => Promise<{ rows: unknown[] }>;
}

export async function applyTenantContext(
  client: QueryableClient,
  context: TenantDbContext,
): Promise<void> {
  const organizationId = assertUuid(context.organizationId, "organizationId");
  await client.query("SELECT set_config('app.organization_id', $1, true)", [organizationId]);
  if (context.facilityId) {
    await client.query("SELECT set_config('app.facility_id', $1, true)", [
      assertUuid(context.facilityId, "facilityId"),
    ]);
  }
  if (context.userId) {
    await client.query("SELECT set_config('app.user_id', $1, true)", [
      assertUuid(context.userId, "userId"),
    ]);
  }
}

/**
 * Run work inside one transaction with the tenant context applied.
 * All tenant-owned queries in the callback are RLS-scoped to the
 * organization; cross-tenant rows are invisible and unwritable.
 */
export async function withTenantTransaction<T>(
  pool: Pool,
  context: TenantDbContext,
  work: (client: PoolClient) => Promise<T>,
): Promise<T> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    await applyTenantContext(client, context);
    const result = await work(client);
    await client.query("COMMIT");
    return result;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}
