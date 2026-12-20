import "reflect-metadata";
import { NestFactory } from "@nestjs/core";
import { DocumentBuilder, SwaggerModule } from "@nestjs/swagger";
import { AppModule } from "./app.module";

async function bootstrap(): Promise<void> {
  const app = await NestFactory.create(AppModule);
  app.setGlobalPrefix("api/v1");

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

  const port = Number(process.env.PORT ?? 3000);
  await app.listen(port);
  console.log(`ClinicFlow API listening on http://localhost:${port}/api/v1`);
  console.log(`OpenAPI docs at http://localhost:${port}/api/docs`);
}

void bootstrap();
