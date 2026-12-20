/**
 * Drizzle Kit config for future schema diffs. Committed migrations
 * are hand-reviewed readable SQL in src/db/migrations and applied by
 * scripts/migrate.mjs; do not auto-apply generated SQL without
 * reviewing RLS policies, composite FKs and exclusion constraints.
 */
export default {
  schema: "./src/db/schema.ts",
  out: "./src/db/migrations",
  dialect: "postgresql",
  dbCredentials: {
    url: process.env.DATABASE_URL ?? "",
  },
};
