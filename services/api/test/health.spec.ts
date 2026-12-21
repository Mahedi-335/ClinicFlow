import { describe, expect, it } from "vitest";
import { healthResponseSchema } from "@clinicflow/shared";
import { HealthController } from "../src/health/health.controller";
import { HealthService } from "../src/health/health.service";

describe("health endpoint", () => {
  it("returns a schema-valid ok response", () => {
    const controller = new HealthController(new HealthService());
    const body = controller.check();
    expect(healthResponseSchema.parse(body).status).toBe("ok");
    expect(body.service).toBe("clinicflow-api");
  });
});
