import "reflect-metadata";
import { NestFactory } from "@nestjs/core";
import { DocumentBuilder, SwaggerModule } from "@nestjs/swagger";
import { AppModule } from "./app.module";
import { QueueGateway } from "./clinic/queue.gateway";
import { createHttpSecurityMiddleware } from "./security/http-security";
import { assertProductionConfig } from "./security/production-config";
import { SafeErrorFilter } from "./security/safe-error.filter";

async function bootstrap(): Promise<void> {
  // Fail closed before opening a port: weak/missing production
  // secrets, memory store, disabled rate limiting, wildcard CORS.
  assertProductionConfig();

  // bodyParser off: the security middleware parses JSON itself with
  // explicit size limits (1 MiB general, 16 MiB document upload).
  const app = await NestFactory.create(AppModule, { bodyParser: false });
  app.setGlobalPrefix("api/v1");
  app.use(createHttpSecurityMiddleware());
  app.useGlobalFilters(new SafeErrorFilter());

  // API docs are a local/dev convenience; in production they stay
  // off unless explicitly enabled behind the clinic's own network.
  const docsEnabled = process.env.NODE_ENV !== "production" || process.env.ENABLE_API_DOCS === "1";
  if (docsEnabled) {
    const config = new DocumentBuilder()
      .setTitle("ClinicFlow API")
      .setDescription(
        "Multi-tenant healthcare management API. Tenant context comes from authenticated membership, never from a client-supplied organization id.",
      )
      .setVersion("0.1.0")
      .addBearerAuth()
      .build();
    const document = SwaggerModule.createDocument(app, config);
    SwaggerModule.setup("api/docs", app, document);
  }

  // Live queue WebSocket: ws://host/api/v1/queue/stream
  app.get(QueueGateway).attach(app.getHttpServer());

  const port = Number(process.env.PORT ?? 3000);
  await app.listen(port);
  console.log(`ClinicFlow API listening on http://localhost:${port}/api/v1`);
  if (docsEnabled) {
    console.log(`OpenAPI docs at http://localhost:${port}/api/docs`);
  }
}

void bootstrap();
