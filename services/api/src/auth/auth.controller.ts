import {
  Body,
  Controller,
  Get,
  Headers,
  HttpCode,
  HttpException,
  Inject,
  Ip,
  Post,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  acceptInvitationSchema,
  loginSchema,
  mfaCodeSchema,
  mfaVerifySchema,
  passwordResetConfirmSchema,
  passwordResetRequestSchema,
  refreshSchema,
  registerOrganizationSchema,
} from "@clinicflow/shared";
import { AuthError, AuthService, type Principal, type RequestMeta } from "./auth.service";
import { AuthGuard, CurrentPrincipal } from "./auth.guard";
import { parseBody } from "./validate";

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

function meta(ip: string, userAgent?: string): RequestMeta {
  return { ipAddress: ip, userAgent: userAgent ?? null };
}

@ApiTags("auth")
@Controller("auth")
export class AuthController {
  constructor(@Inject(AuthService) private readonly auth: AuthService) {}

  @Post("register-organization")
  register(
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(registerOrganizationSchema, body);
    return run(() => this.auth.registerOrganization(input, meta(ip, userAgent)));
  }

  @Post("login")
  @HttpCode(200)
  login(
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(loginSchema, body);
    return run(() => this.auth.login(input, meta(ip, userAgent)));
  }

  @Post("mfa/verify")
  @HttpCode(200)
  verifyMfa(
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(mfaVerifySchema, body);
    return run(() =>
      this.auth.verifyMfaChallenge(input.challengeToken, input.code, meta(ip, userAgent)),
    );
  }

  @Post("refresh")
  @HttpCode(200)
  refresh(
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(refreshSchema, body);
    return run(() => this.auth.refresh(input.refreshToken, meta(ip, userAgent)));
  }

  @Post("logout")
  @HttpCode(200)
  async logout(
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<{ ok: true }> {
    const input = parseBody(refreshSchema, body);
    await run(() => this.auth.logout(input.refreshToken, meta(ip, userAgent)));
    return { ok: true };
  }

  @Post("password-reset/request")
  @HttpCode(200)
  async requestPasswordReset(@Body() body: unknown): Promise<{ ok: true }> {
    const input = parseBody(passwordResetRequestSchema, body);
    await this.auth.requestPasswordReset(input.email);
    return { ok: true };
  }

  @Post("password-reset/confirm")
  @HttpCode(200)
  async confirmPasswordReset(@Body() body: unknown): Promise<{ ok: true }> {
    const input = parseBody(passwordResetConfirmSchema, body);
    await run(() => this.auth.confirmPasswordReset(input.token, input.newPassword));
    return { ok: true };
  }

  @Post("invitations/accept")
  @HttpCode(200)
  acceptInvitation(
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(acceptInvitationSchema, body);
    return run(() =>
      this.auth.acceptInvitation(
        input.token,
        input.password,
        input.displayName,
        meta(ip, userAgent),
      ),
    );
  }

  @Get("me")
  @ApiBearerAuth()
  @UseGuards(AuthGuard)
  me(@CurrentPrincipal() principal: Principal): unknown {
    return {
      userId: principal.userId,
      email: principal.email,
      displayName: principal.displayName,
      organizationId: principal.organizationId,
      membershipId: principal.membershipId,
      roles: principal.roles,
    };
  }

  @Post("mfa/enrol")
  @ApiBearerAuth()
  @UseGuards(AuthGuard)
  enrolMfa(@CurrentPrincipal() principal: Principal): Promise<unknown> {
    return run(() => this.auth.enrolMfa(principal));
  }

  @Post("mfa/confirm")
  @ApiBearerAuth()
  @UseGuards(AuthGuard)
  confirmMfa(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(mfaCodeSchema, body);
    return run(() => this.auth.confirmMfa(principal, input.code, meta(ip, userAgent)));
  }

  @Post("mfa/disable")
  @ApiBearerAuth()
  @UseGuards(AuthGuard)
  async disableMfa(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<{ ok: true }> {
    const input = parseBody(mfaCodeSchema, body);
    await run(() => this.auth.disableMfa(principal, input.code, meta(ip, userAgent)));
    return { ok: true };
  }
}
