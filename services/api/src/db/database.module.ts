import { Global, Module } from "@nestjs/common";
import { drizzle, type NodePgDatabase } from "drizzle-orm/node-postgres";
import { Pool } from "pg";
import * as schema from "./schema";

export const DATABASE_POOL = "DATABASE_POOL";
export const DATABASE = "DATABASE";

export type ClinicFlowDatabase = NodePgDatabase<typeof schema>;

/**
 * Database wiring. The pool is created lazily from DATABASE_URL; when
 * it is absent (unit tests, health-only runs) providers are null and
 * the API still boots. The runtime connection must use the
 * clinicflow_app role (no BYPASSRLS); migrations/seeds use the
 * migrator role. See README "Database".
 */
@Global()
@Module({
  providers: [
    {
      provide: DATABASE_POOL,
      useFactory: (): Pool | null => {
        const connectionString = process.env.DATABASE_URL;
        if (!connectionString) {
          return null;
        }
        return new Pool({ connectionString, max: 10 });
      },
    },
    {
      provide: DATABASE,
      useFactory: (pool: Pool | null): ClinicFlowDatabase | null =>
        pool ? drizzle(pool, { schema }) : null,
      inject: [DATABASE_POOL],
    },
  ],
  exports: [DATABASE_POOL, DATABASE],
})
export class DatabaseModule {}
