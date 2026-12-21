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
  Query,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  appointmentCancelSchema,
  appointmentConfirmSchema,
  appointmentCreateSchema,
  appointmentListQuerySchema,
  appointmentRescheduleSchema,
  appointmentSlotsQuerySchema,
  appointmentTransitionSchema,
  noShowReportQuerySchema,
  walkInCreateSchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal, RequirePermission } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { ClinicError } from "./clinic.service";
import { SchedulingService } from "./scheduling.service";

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

/**
 * Appointments. Routes carrying a facility id are guarded with
 * facility-scoped appointments.manage; by-id routes load the
 * appointment first and check the permission against its facility
 * in the service (facility-scoped grants keep working).
 */
@ApiTags("appointments")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("appointments")
export class AppointmentsController {
  constructor(@Inject(SchedulingService) private readonly scheduling: SchedulingService) {}

  @Get("slots")
  @RequirePermission("appointments.manage", "query.facilityId")
  slots(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(appointmentSlotsQuerySchema, query);
    return run(() => this.scheduling.availableSlots(principal, input));
  }

  @Get("reports/no-show")
  noShowReport(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(noShowReportQuerySchema, query);
    return run(() => this.scheduling.noShowReport(principal, input));
  }

  @Post()
  @RequirePermission("appointments.manage", "body.facilityId")
  create(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
    @Headers("idempotency-key") idempotencyKey?: string,
  ): Promise<unknown> {
    const input = parseBody(appointmentCreateSchema, body);
    if (!input.idempotencyKey && idempotencyKey) input.idempotencyKey = idempotencyKey;
    return run(() => this.scheduling.createAppointment(principal, input, meta(ip, userAgent)));
  }

  @Post("walk-in")
  @RequirePermission("appointments.manage", "body.facilityId")
  walkIn(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
    @Headers("idempotency-key") idempotencyKey?: string,
  ): Promise<unknown> {
    const input = parseBody(walkInCreateSchema, body);
    if (!input.idempotencyKey && idempotencyKey) input.idempotencyKey = idempotencyKey;
    return run(() => this.scheduling.createWalkIn(principal, input, meta(ip, userAgent)));
  }

  @Get()
  list(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(appointmentListQuerySchema, query);
    return run(() => this.scheduling.listAppointments(principal, input));
  }

  @Get(":id")
  get(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.scheduling.getAppointment(principal, id));
  }

  @Post(":id/confirm")
  @HttpCode(200)
  confirm(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(appointmentConfirmSchema, body ?? {});
    return run(() =>
      this.scheduling.confirmAppointment(
        principal,
        id,
        meta(ip, userAgent),
        input.reminderOffsetsMinutes,
      ),
    );
  }

  @Post(":id/reschedule")
  @HttpCode(200)
  reschedule(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(appointmentRescheduleSchema, body);
    return run(() =>
      this.scheduling.rescheduleAppointment(principal, id, input, meta(ip, userAgent)),
    );
  }

  @Post(":id/cancel")
  @HttpCode(200)
  cancel(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(appointmentCancelSchema, body ?? {});
    return run(() =>
      this.scheduling.cancelAppointment(principal, id, input.reason ?? null, meta(ip, userAgent)),
    );
  }

  @Post(":id/no-show")
  @HttpCode(200)
  noShow(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(appointmentTransitionSchema, body ?? {});
    return run(() =>
      this.scheduling.markNoShow(principal, id, input.note ?? null, meta(ip, userAgent)),
    );
  }

  @Post(":id/check-in")
  @HttpCode(200)
  checkIn(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.scheduling.checkIn(principal, id, meta(ip, userAgent)));
  }
}
