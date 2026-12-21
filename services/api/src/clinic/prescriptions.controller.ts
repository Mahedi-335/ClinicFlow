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
  prescriptionAmendSchema,
  prescriptionCreateSchema,
  prescriptionListQuerySchema,
  prescriptionSignSchema,
  prescriptionUpdateSchema,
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
 * Prescription builder endpoints. Signed prescriptions are never
 * edited in place: amend creates a new signed version. Allergy
 * matches return 409 allergy_warning until the prescriber confirms.
 */
@ApiTags("prescriptions")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("prescriptions")
export class PrescriptionsController {
  constructor(@Inject(ConsultationService) private readonly consultation: ConsultationService) {}

  @Post()
  create(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(prescriptionCreateSchema, body);
    return run(() => this.consultation.createPrescription(principal, input, meta(ip, userAgent)));
  }

  @Get()
  list(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(prescriptionListQuerySchema, query);
    return run(() => this.consultation.listPrescriptions(principal, input));
  }

  @Get(":id")
  get(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.consultation.getPrescription(principal, id, meta(ip, userAgent)));
  }

  @Patch(":id")
  @HttpCode(200)
  updateDraft(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(prescriptionUpdateSchema, body);
    return run(() =>
      this.consultation.updatePrescriptionDraft(principal, id, input, meta(ip, userAgent)),
    );
  }

  @Post(":id/sign")
  @HttpCode(200)
  sign(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(prescriptionSignSchema, body ?? {});
    return run(() =>
      this.consultation.signPrescription(
        principal,
        id,
        input.confirmAllergyWarning,
        meta(ip, userAgent),
      ),
    );
  }

  @Post(":id/amend")
  @HttpCode(200)
  amend(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(prescriptionAmendSchema, body);
    return run(() =>
      this.consultation.amendPrescription(principal, id, input, meta(ip, userAgent)),
    );
  }

  @Post(":id/cancel")
  @HttpCode(200)
  cancel(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.consultation.cancelPrescriptionDraft(principal, id, meta(ip, userAgent)));
  }

  @Get(":id/versions")
  versions(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.consultation.listPrescriptionVersions(principal, id));
  }

  @Get(":id/print-data")
  printData(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.consultation.prescriptionPrintData(principal, id, meta(ip, userAgent)));
  }
}
