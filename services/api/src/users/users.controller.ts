import {
  Body,
  Controller,
  Get,
  Headers,
  HttpCode,
  HttpException,
  Inject,
  Ip,
  Param,
  Post,
  Put,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { inviteUserSchema, roleAssignmentSchema } from "@clinicflow/shared";
import { AuthError, AuthService, type Principal } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal, RequirePermission } from "../auth/auth.guard";
import { AUTH_STORE, type AuthStore } from "../auth/store";
import { parseBody } from "../auth/validate";

async function run<T>(work: () => Promise<T>): Promise<T> {
  try {
    return await work();
  } catch (error) {
    if (error instanceof AuthError) {
      throw new HttpException(error.message, error.statusCode);
    }
    throw error;
  }
}

@ApiTags("users")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller()
export class UsersController {
  constructor(
    @Inject(AuthService) private readonly auth: AuthService,
    @Inject(AUTH_STORE) private readonly store: AuthStore,
  ) {}

  @Get("users")
  @RequirePermission("users.manage")
  list(@CurrentPrincipal() principal: Principal): Promise<unknown> {
    return this.auth.listMembers(principal);
  }

  @Post("users/invite")
  @RequirePermission("users.manage")
  invite(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(inviteUserSchema, body);
    return run(() =>
      this.auth.inviteUser(principal, input, {
        ipAddress: ip,
        userAgent: userAgent ?? null,
      }),
    );
  }

  @Post("users/:membershipId/suspend")
  @HttpCode(200)
  @RequirePermission("users.manage")
  suspend(
    @CurrentPrincipal() principal: Principal,
    @Param("membershipId") membershipId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.auth.setMembershipStatus(principal, membershipId, "suspended", {
        ipAddress: ip,
        userAgent: userAgent ?? null,
      }),
    );
  }

  @Post("users/:membershipId/reactivate")
  @HttpCode(200)
  @RequirePermission("users.manage")
  reactivate(
    @CurrentPrincipal() principal: Principal,
    @Param("membershipId") membershipId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.auth.setMembershipStatus(principal, membershipId, "active", {
        ipAddress: ip,
        userAgent: userAgent ?? null,
      }),
    );
  }

  @Post("users/:membershipId/revoke")
  @HttpCode(200)
  @RequirePermission("users.manage")
  revoke(
    @CurrentPrincipal() principal: Principal,
    @Param("membershipId") membershipId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.auth.setMembershipStatus(principal, membershipId, "revoked", {
        ipAddress: ip,
        userAgent: userAgent ?? null,
      }),
    );
  }

  @Put("users/:membershipId/roles")
  @RequirePermission("roles.manage")
  assignRoles(
    @CurrentPrincipal() principal: Principal,
    @Param("membershipId") membershipId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(roleAssignmentSchema, body);
    return run(() =>
      this.auth.assignRoles(principal, membershipId, input, {
        ipAddress: ip,
        userAgent: userAgent ?? null,
      }),
    );
  }

  @Get("roles")
  @RequirePermission("roles.manage")
  async roles(): Promise<unknown> {
    return this.store.withoutTenant((tx) => tx.listSystemRoles());
  }
}
