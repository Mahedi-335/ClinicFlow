import { Module } from "@nestjs/common";
import type { Pool } from "pg";
import { DATABASE_POOL } from "../db/database.module";
import { FacilitiesController } from "../facilities/facilities.controller";
import { OrganizationsController } from "../organizations/organizations.controller";
import { UsersController } from "../users/users.controller";
import { AuthController } from "./auth.controller";
import { AuthGuard } from "./auth.guard";
import { AuthError, AuthService } from "./auth.service";
import { jwtSecret } from "./crypto";
import { ConsoleEmailProvider, EMAIL_PROVIDER } from "./email";
import { MemoryAuthStore } from "./memory-store";
import { PgAuthStore, pgPoolAdapter } from "./pg-store";
import { AUTH_STORE, type AuthStore } from "./store";

/** Without a database, auth endpoints fail closed with 503 instead
 *  of silently using volatile memory. AUTH_STORE=memory is an
 *  explicit opt-in for local demos/tests only. */
function unavailableStore(): AuthStore {
  const fail = (): never => {
    throw new AuthError(503, "database is not configured (DATABASE_URL missing)");
  };
  return new Proxy({} as AuthStore, {
    get: (_target, prop) => {
      // Let Nest/framework introspection pass; only store methods fail.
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
  controllers: [AuthController, OrganizationsController, UsersController, FacilitiesController],
  providers: [
    {
      provide: AUTH_STORE,
      useFactory: (pool: Pool | null): AuthStore => {
        jwtSecret(); // fail closed in production when secret is missing
        if (pool) return new PgAuthStore(pgPoolAdapter(pool));
        if (process.env.AUTH_STORE === "memory") return new MemoryAuthStore();
        return unavailableStore();
      },
      inject: [DATABASE_POOL],
    },
    { provide: EMAIL_PROVIDER, useClass: ConsoleEmailProvider },
    {
      provide: AuthService,
      useFactory: (store: AuthStore, email: ConsoleEmailProvider) => new AuthService(store, email),
      inject: [AUTH_STORE, EMAIL_PROVIDER],
    },
    AuthGuard,
  ],
  exports: [AUTH_STORE, AuthService, AuthGuard],
})
export class AuthModule {}
