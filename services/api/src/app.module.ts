import { Module } from "@nestjs/common";
import { AuthModule } from "./auth/auth.module";
import { ClinicModule } from "./clinic/clinic.module";
import { DatabaseModule } from "./db/database.module";
import { HealthModule } from "./health/health.module";

@Module({
  imports: [DatabaseModule, HealthModule, AuthModule, ClinicModule],
})
export class AppModule {}
