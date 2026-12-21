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
  Query,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  notificationCreateSchema,
  notificationListQuerySchema,
  notificationPreferenceSchema,
  notificationProcessSchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { ClinicError } from "./clinic.service";
import { NotificationsService } from "./notifications.service";

async function run<T>(work: () => Promise<T>): Promise<T> {
  try {
    return await work();
  } catch (error) {
    if (error instanceof ClinicError) {
      throw new HttpException(
        error.details ? { message: error.message, ...error.details } : error.message,
        error.statusCode,
      );
    }
    throw error;
  }
}

function meta(ip: string, userAgent?: string): RequestMeta {
  return { ipAddress: ip, userAgent: userAgent ?? null };
}

/** Notification delivery, retry, failure log and consent/opt-out. */
@ApiTags("notifications")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("notifications")
export class NotificationsController {
  constructor(@Inject(NotificationsService) private readonly notifications: NotificationsService) {}

  @Post()
  create(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(notificationCreateSchema, body);
    return run(() => this.notifications.createNotification(principal, input, meta(ip, userAgent)));
  }

  @Get()
  list(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(notificationListQuerySchema, query);
    return run(() => this.notifications.listNotifications(principal, input));
  }

  @Post("process-due")
  @HttpCode(200)
  processDue(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(notificationProcessSchema, body ?? {});
    return run(() => this.notifications.processDue(principal, input, meta(ip, userAgent)));
  }

  @Get("preferences/:patientId")
  getPreferences(
    @CurrentPrincipal() principal: Principal,
    @Param("patientId") patientId: string,
  ): Promise<unknown> {
    return run(() => this.notifications.getPreferences(principal, patientId));
  }

  @Put("preferences/:patientId")
  @HttpCode(200)
  setPreference(
    @CurrentPrincipal() principal: Principal,
    @Param("patientId") patientId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(notificationPreferenceSchema, body);
    return run(() =>
      this.notifications.setPreference(principal, patientId, input, meta(ip, userAgent)),
    );
  }

  @Get(":id")
  get(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.notifications.getNotification(principal, id));
  }

  @Post(":id/mark-read")
  @HttpCode(200)
  markRead(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.notifications.markNotificationRead(principal, id, meta(ip, userAgent)));
  }

  @Post(":id/retry")
  @HttpCode(200)
  retry(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.notifications.retryNotification(principal, id, meta(ip, userAgent)));
  }
}
