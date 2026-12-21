import { Module } from "@nestjs/common";
import type { Pool } from "pg";
import { AuthModule } from "../auth/auth.module";
import { DATABASE_POOL } from "../db/database.module";
import { pgPoolAdapter } from "../auth/pg-store";
import { AuthService } from "../auth/auth.service";
import { AUTH_STORE, type AuthStore } from "../auth/store";
import { AppointmentsController } from "./appointments.controller";
import { BillingController } from "./billing.controller";
import { BillingService } from "./billing.service";
import { NotificationsController } from "./notifications.controller";
import { NotificationsService, notificationAdaptersFromEnv } from "./notifications.service";
import { ReportsController } from "./reports.controller";
import { ReportsService } from "./reports.service";
import { ClinicError, ClinicService } from "./clinic.service";
import { ConsultationService } from "./consultation.service";
import { DiagnosticsController } from "./diagnostics.controller";
import { DiagnosticsService } from "./diagnostics.service";
import { EncountersController } from "./encounters.controller";
import { PrescriptionsController } from "./prescriptions.controller";
import { QUEUE_EVENTS, QueueEvents } from "./queue-events";
import { QueueGateway } from "./queue.gateway";
import { QueuesController } from "./queues.controller";
import { SchedulingService } from "./scheduling.service";
import { MemoryClinicStore } from "./memory-store";
import { PatientsController, PatientDocumentsController } from "./patients.controller";
import { PgClinicStore } from "./pg-store";
import { PractitionersController } from "./practitioners.controller";
import { DOCUMENT_STORAGE, documentStorageFromEnv, type DocumentStorage } from "./storage";
import { CLINIC_STORE, type ClinicStore } from "./store";

/** Without a database, clinic endpoints fail closed with 503.
 *  AUTH_STORE=memory also enables the in-memory clinic store for
 *  local demos/tests only. */
function unavailableStore(): ClinicStore {
  const fail = (): never => {
    throw new ClinicError(503, "database is not configured (DATABASE_URL missing)");
  };
  return new Proxy({} as ClinicStore, {
    get: (_target, prop) => {
      if (
        typeof prop === "symbol" ||
        prop === "then" ||
        prop === "onModuleInit" ||
        prop === "onModuleDestroy" ||
        prop === "onApplicationBootstrap" ||
        prop === "onApplicationShutdown" ||
        prop === "beforeApplicationShutdown"
      ) {
        return undefined;
      }
      return fail;
    },
  });
}

@Module({
  imports: [AuthModule],
  controllers: [
    PatientsController,
    PatientDocumentsController,
    PractitionersController,
    AppointmentsController,
    QueuesController,
    EncountersController,
    PrescriptionsController,
    DiagnosticsController,
    BillingController,
    NotificationsController,
    ReportsController,
  ],
  providers: [
    {
      provide: CLINIC_STORE,
      useFactory: (pool: Pool | null, authStore: AuthStore): ClinicStore => {
        if (pool) return new PgClinicStore(pgPoolAdapter(pool));
        if (process.env.AUTH_STORE === "memory") return new MemoryClinicStore(authStore);
        return unavailableStore();
      },
      inject: [DATABASE_POOL, AUTH_STORE],
    },
    {
      provide: DOCUMENT_STORAGE,
      useFactory: (): DocumentStorage => documentStorageFromEnv(),
    },
    { provide: QUEUE_EVENTS, useFactory: (): QueueEvents => new QueueEvents() },
    {
      provide: SchedulingService,
      useFactory: (store: ClinicStore, events: QueueEvents) => new SchedulingService(store, events),
      inject: [CLINIC_STORE, QUEUE_EVENTS],
    },
    {
      provide: QueueGateway,
      useFactory: (auth: AuthService, store: ClinicStore, events: QueueEvents) =>
        new QueueGateway(auth, store, events),
      inject: [AuthService, CLINIC_STORE, QUEUE_EVENTS],
    },
    {
      provide: ConsultationService,
      useFactory: (store: ClinicStore, events: QueueEvents) =>
        new ConsultationService(store, events),
      inject: [CLINIC_STORE, QUEUE_EVENTS],
    },
    {
      provide: DiagnosticsService,
      useFactory: (store: ClinicStore) => new DiagnosticsService(store),
      inject: [CLINIC_STORE],
    },
    {
      provide: BillingService,
      useFactory: (store: ClinicStore) => new BillingService(store),
      inject: [CLINIC_STORE],
    },
    {
      provide: NotificationsService,
      useFactory: (store: ClinicStore) =>
        new NotificationsService(store, notificationAdaptersFromEnv()),
      inject: [CLINIC_STORE],
    },
    {
      provide: ReportsService,
      useFactory: (store: ClinicStore) => new ReportsService(store),
      inject: [CLINIC_STORE],
    },
    {
      provide: ClinicService,
      useFactory: (store: ClinicStore, storage: DocumentStorage) =>
        new ClinicService(store, storage),
      inject: [CLINIC_STORE, DOCUMENT_STORAGE],
    },
  ],
})
export class ClinicModule {}
export { QueueGateway };
