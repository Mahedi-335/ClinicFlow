/**
 * ClinicFlow seed runner: system roles/permissions only.
 * No patient data, no users, no secrets. Idempotent.
 * Run as the migrator role after migrations.
 *
 * Usage: DATABASE_URL=postgres://... npm run db:seed
 */
import { readdir, readFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import pg from "pg";

const here = path.dirname(fileURLToPath(import.meta.url));
const seedDir = path.join(here, "..", "src", "db", "seed");

async function main() {
  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    console.error("DATABASE_URL is required to run the seed.");
    process.exit(1);
  }
  const client = new pg.Client({ connectionString });
  await client.connect();
  try {
    const files = (await readdir(seedDir))
      .filter((name) => name.endsWith(".sql"))
      .sort();
    for (const file of files) {
      const sql = await readFile(path.join(seedDir, file), "utf8");
      console.log(`seed ${file}`);
      await client.query(sql);
    }
    const roles = await client.query(
      "SELECT count(*)::int AS count FROM roles WHERE organization_id IS NULL",
    );
    const permissions = await client.query(
      "SELECT count(*)::int AS count FROM permissions",
    );
    console.log(
      `Seed done. System roles: ${roles.rows[0].count}, permissions: ${permissions.rows[0].count}.`,
    );
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error("Seed failed:", error.message);
  process.exit(1);
});
