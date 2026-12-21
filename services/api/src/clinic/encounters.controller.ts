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
  Patch,
  Post,
  Query,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  clinicalNoteAmendSchema,
  clinicalNoteDraftSchema,
  encounterCancelSchema,
  encounterListQuerySchema,
  encounterStartSchema,
  vitalsCreateSchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { ClinicError } from "./clinic.service";
import { ConsultationService } from "./consultation.service";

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
 * Consultation endpoints. Permission checks run in the service
 * against the encounter's facility so facility-scoped grants work;
 * receptionist/billing have no encounters.* permission and get 403.
 */
@ApiTags("encounters")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("encounters")
export class EncountersController {
  constructor(@Inject(ConsultationService) private readonly consultation: ConsultationService) {}

  @Post()
  start(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(encounterStartSchema, body);
    return run(() => this.consultation.startEncounter(principal, input, meta(ip, userAgent)));
  }

  @Get()
  list(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(encounterListQuerySchema, query);
    return run(() => this.consultation.listEncounters(principal, input));
  }

  @Get(":id")
  workspace(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.consultation.getWorkspace(principal, id, meta(ip, userAgent)));
  }

  @Post(":id/complete")
  @HttpCode(200)
  complete(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.consultation.completeEncounter(principal, id, meta(ip, userAgent)));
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
    const input = parseBody(encounterCancelSchema, body);
    return run(() => this.consultation.cancelEncounter(principal, id, input, meta(ip, userAgent)));
  }

  @Post(":id/vitals")
  recordVitals(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(vitalsCreateSchema, body);
    return run(() => this.consultation.recordVitals(principal, id, input, meta(ip, userAgent)));
  }

  @Get(":id/vitals")
  listVitals(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.consultation.listVitals(principal, id));
  }

  @Get(":id/note")
  getNote(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.consultation.getNote(principal, id, meta(ip, userAgent)));
  }

  @Patch(":id/note")
  @HttpCode(200)
  saveNoteDraft(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(clinicalNoteDraftSchema, body);
    return run(() => this.consultation.saveNoteDraft(principal, id, input, meta(ip, userAgent)));
  }

  @Post(":id/note/sign")
  @HttpCode(200)
  signNote(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.consultation.signNote(principal, id, meta(ip, userAgent)));
  }

  @Post(":id/note/amend")
  @HttpCode(200)
  amendNote(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(clinicalNoteAmendSchema, body);
    return run(() => this.consultation.amendNote(principal, id, input, meta(ip, userAgent)));
  }

  @Get(":id/note/versions")
  noteVersions(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
  ): Promise<unknown> {
    return run(() => this.consultation.listNoteVersions(principal, id));
  }
}
