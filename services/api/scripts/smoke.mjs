// Boots the built API on a test port, checks /health and the OpenAPI
// document, then shuts it down. Run after `npm run build`.
import { spawn } from "node:child_process";
import { setTimeout as sleep } from "node:timers/promises";

const port = 3210;
const base = `http://127.0.0.1:${port}`;
const server = spawn("node", ["dist/main.js"], {
  cwd: new URL("..", import.meta.url),
  env: { ...process.env, PORT: String(port) },
  stdio: ["ignore", "pipe", "pipe"],
});
let output = "";
server.stdout.on("data", (d) => (output += d));
server.stderr.on("data", (d) => (output += d));

try {
  let health;
  for (let i = 0; i < 50; i++) {
    try {
      const res = await fetch(`${base}/api/v1/health`);
      if (res.ok) {
        health = await res.json();
        break;
      }
    } catch {
      // server not up yet
    }
    await sleep(200);
  }
  if (!health || health.status !== "ok") {
    throw new Error(`health check failed: ${JSON.stringify(health)}\n${output}`);
  }
  console.log("health:", JSON.stringify(health));

  const specRes = await fetch(`${base}/api/docs-json`);
  if (!specRes.ok) throw new Error(`openapi fetch failed: ${specRes.status}`);
  const spec = await specRes.json();
  if (!spec.paths?.["/api/v1/health"]) {
    throw new Error("openapi document is missing /api/v1/health");
  }
  console.log("openapi: title=%s paths=%s", spec.info.title, Object.keys(spec.paths).join(","));
  console.log("SMOKE OK");
} finally {
  server.kill("SIGTERM");
}
