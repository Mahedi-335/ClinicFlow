import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Headers,
  HttpException,
  Inject,
  Ip,
  Param,
  Patch,
  Put,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  MODULES,
  moduleToggleSchema,
  organizationUpdateSchema,
  type ModuleCode,
} from "@clinicflow/shared";
import { AuthError, AuthService, type Principal } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal, RequirePermission } from "../auth/auth.guard";
import { AUTH_STORE, type AuthStore } from "../auth/store";
import { parseBody } from "../auth/validate";

@ApiTags("organizations")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller()
export class OrganizationsController {
  constructor(
    @Inject(AuthService) private readonly auth: AuthService,
    @Inject(AUTH_STORE) private readonly store: AuthStore,
  ) {}

  @Get("organizations/current")
  async current(@CurrentPrincipal() principal: Principal): Promise<unknown> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const organization = await tx.findOrganizationById(principal.organizationId);
      if (!organization) throw new HttpException("organization not found", 404);
      return organization;
    });
  }

  @Patch("organizations/current")
  @RequirePermission("organization.manage")
  async update(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(organizationUpdateSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const organization = await tx.updateOrganization(principal.organizationId, input);
      if (!organization) throw new HttpException("organization not found", 404);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "organization.updated",
        entityType: "organization",
        entityId: principal.organizationId,
        after: { ...input },
        ipAddress: ip,
        userAgent: userAgent ?? null,
      });
      return organization;
    });
  }

  @Get("modules")
  listModules(@CurrentPrincipal() principal: Principal): Promise<unknown> {
    return this.auth.listModules(principal);
  }

  @Put("modules/:code")
  @RequirePermission("organization.manage")
  async setModule(
    @CurrentPrincipal() principal: Principal,
    @Param("code") code: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    if (!(MODULES as readonly string[]).includes(code)) {
      throw new BadRequestException(`unknown module: ${code}`);
    }
    const input = parseBody(moduleToggleSchema, body);
    try {
      return await this.auth.setModule(principal, code as ModuleCode, input.enabled, {
        ipAddress: ip,
        userAgent: userAgent ?? null,
      });
    } catch (error) {
      if (error instanceof AuthError) {
        throw new HttpException(error.message, error.statusCode);
      }
      throw error;
    }
  }
}
