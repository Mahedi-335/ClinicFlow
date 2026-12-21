import { Injectable } from "@nestjs/common";
import { healthResponseSchema, type HealthResponse } from "@clinicflow/shared";

@Injectable()
export class HealthService {
  private readonly startedAt = Date.now();

  check(): HealthResponse {
    return healthResponseSchema.parse({
      status: "ok",
      service: "clinicflow-api",
      version: process.env.npm_package_version ?? "0.1.0",
      timestamp: new Date().toISOString(),
      uptimeSeconds: Math.floor((Date.now() - this.startedAt) / 1000),
    });
  }
}
