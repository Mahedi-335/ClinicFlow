import {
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
import { queueListQuerySchema } from "@clinicflow/shared";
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
 * Live queue. Staff views need queue.manage; the privacy-safe
 * display needs queue.manage or appointments.manage and never
 * contains patient identity. By-id routes check the permission
 * against the queue/entry facility in the service.
 * Live updates: WebSocket /api/v1/queue/stream (see
 * docs/appointments-queue.md).
 */
@ApiTags("queues")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("queues")
export class QueuesController {
  constructor(@Inject(SchedulingService) private readonly scheduling: SchedulingService) {}

  @Get()
  @RequirePermission("queue.manage", "query.facilityId")
  list(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(queueListQuerySchema, query);
    return run(() => this.scheduling.listQueues(principal, input));
  }

  @Get("display")
  display(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(queueListQuerySchema, query);
    return run(() => this.scheduling.queueDisplay(principal, input));
  }

  @Get(":id")
  get(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.scheduling.getQueue(principal, id));
  }

  @Get(":id/display")
  displayById(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.scheduling.queueDisplayById(principal, id));
  }

  @Post(":id/call-next")
  @HttpCode(200)
  callNext(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.scheduling.callNext(principal, id, meta(ip, userAgent)));
  }

  @Post("entries/:entryId/recall")
  @HttpCode(200)
  recall(
    @CurrentPrincipal() principal: Principal,
    @Param("entryId") entryId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.scheduling.recallEntry(principal, entryId, meta(ip, userAgent)));
  }

  @Post("entries/:entryId/skip")
  @HttpCode(200)
  skip(
    @CurrentPrincipal() principal: Principal,
    @Param("entryId") entryId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.scheduling.skipEntry(principal, entryId, meta(ip, userAgent)));
  }

  @Post("entries/:entryId/serving")
  @HttpCode(200)
  serving(
    @CurrentPrincipal() principal: Principal,
    @Param("entryId") entryId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.scheduling.servingEntry(principal, entryId, meta(ip, userAgent)));
  }

  @Post("entries/:entryId/complete")
  @HttpCode(200)
  complete(
    @CurrentPrincipal() principal: Principal,
    @Param("entryId") entryId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.scheduling.completeEntry(principal, entryId, meta(ip, userAgent)));
  }
}
