// Exports the OpenAPI contract to docs/openapi.json by booting the
// built API briefly. The mobile client is generated from this file;
// until codegen is wired in CI, apps/mobile keeps a typed stub that
// must match this contract.
import { spawn } from "node:child_process";
import { mkdir, writeFile } from "node:fs/promises";
import { setTimeout as sleep } from "node:timers/promises";

const port = 3211;
const base = `http://127.0.0.1:${port}`;
const server = spawn("node", ["dist/main.js"], {
  cwd: new URL("..", import.meta.url),
  env: { ...process.env, PORT: String(port) },
  stdio: "ignore",
});

try {
  let spec;
  for (let i = 0; i < 50; i++) {
    try {
      const res = await fetch(`${base}/api/docs-json`);
      if (res.ok) {
        spec = await res.json();
        break;
      }
    } catch {
      // server not up yet
    }
    await sleep(200);
  }
  if (!spec) throw new Error("could not fetch OpenAPI document from built API");
  const outDir = new URL("../../../docs/", import.meta.url);
  await mkdir(outDir, { recursive: true });
  await writeFile(new URL("openapi.json", outDir), JSON.stringify(spec, null, 2) + "\n");
  console.log("wrote docs/openapi.json");
} finally {
  server.kill("SIGTERM");
}
