import {
  Body,
  Controller,
  Delete,
  Get,
  Headers,
  HttpCode,
  HttpException,
  Inject,
  Ip,
  Param,
  Patch,
  Post,
  Put,
  Query,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  availabilityInputSchema,
  availabilitySlotsQuerySchema,
  availabilityUpdateSchema,
  capacityRuleInputSchema,
  patientSearchQuerySchema,
  practitionerAssignmentInputSchema,
  practitionerAssignmentUpdateSchema,
  practitionerCreateSchema,
  practitionerCredentialInputSchema,
  practitionerExceptionInputSchema,
  practitionerUpdateSchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal, RequirePermission } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { ClinicError, ClinicService } from "./clinic.service";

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
 * Practitioners and scheduling setup. Reads need patients.read
 * (staff who work with patients/appointments); writes need
 * facility.manage, facility-scoped where the route carries a
 * facility id. Availability slots need appointments.manage.
 */
@ApiTags("practitioners")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("practitioners")
export class PractitionersController {
  constructor(@Inject(ClinicService) private readonly clinic: ClinicService) {}

  @Post()
  @RequirePermission("facility.manage")
  create(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(practitionerCreateSchema, body);
    return run(() => this.clinic.createPractitioner(principal, input, meta(ip, userAgent)));
  }

  @Get()
  @RequirePermission("patients.read", "query.facilityId", { facilityOptional: true })
  list(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(patientSearchQuerySchema, query);
    return run(() =>
      this.clinic.listPractitioners(principal, input.query, input.page, input.pageSize),
    );
  }

  @Get(":id")
  @RequirePermission("patients.read", "query.facilityId", { facilityOptional: true })
  get(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.clinic.getPractitioner(principal, id));
  }

  @Patch(":id")
  @RequirePermission("facility.manage")
  update(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(practitionerUpdateSchema, body);
    return run(() => this.clinic.updatePractitioner(principal, id, input, meta(ip, userAgent)));
  }

  @Post(":id/credentials")
  @RequirePermission("facility.manage")
  addCredential(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(practitionerCredentialInputSchema, body);
    return run(() => this.clinic.addCredential(principal, id, input, meta(ip, userAgent)));
  }

  @Patch(":id/credentials/:credentialId")
  @RequirePermission("facility.manage")
  updateCredential(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("credentialId") credentialId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(practitionerCredentialInputSchema, body);
    return run(() =>
      this.clinic.updateCredential(principal, id, credentialId, input, meta(ip, userAgent)),
    );
  }

  @Delete(":id/credentials/:credentialId")
  @HttpCode(200)
  @RequirePermission("facility.manage")
  deleteCredential(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("credentialId") credentialId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.clinic.deleteCredential(principal, id, credentialId, meta(ip, userAgent)),
    );
  }

  @Post(":id/assignments")
  @RequirePermission("facility.manage", "body.facilityId")
  addAssignment(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(practitionerAssignmentInputSchema, body);
    return run(() => this.clinic.addAssignment(principal, id, input, meta(ip, userAgent)));
  }

  @Patch(":id/assignments/:assignmentId")
  @RequirePermission("facility.manage")
  updateAssignment(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("assignmentId") assignmentId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(practitionerAssignmentUpdateSchema, body);
    return run(() =>
      this.clinic.updateAssignment(principal, id, assignmentId, input, meta(ip, userAgent)),
    );
  }

  @Delete(":id/assignments/:assignmentId")
  @HttpCode(200)
  @RequirePermission("facility.manage")
  deleteAssignment(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("assignmentId") assignmentId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.clinic.deleteAssignment(principal, id, assignmentId, meta(ip, userAgent)),
    );
  }

  @Post(":id/availability")
  @RequirePermission("facility.manage", "body.facilityId")
  addAvailability(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(availabilityInputSchema, body);
    return run(() => this.clinic.addAvailability(principal, id, input, meta(ip, userAgent)));
  }

  @Patch(":id/availability/:availabilityId")
  @RequirePermission("facility.manage")
  updateAvailability(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("availabilityId") availabilityId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(availabilityUpdateSchema, body);
    return run(() =>
      this.clinic.updateAvailability(principal, id, availabilityId, input, meta(ip, userAgent)),
    );
  }

  @Delete(":id/availability/:availabilityId")
  @HttpCode(200)
  @RequirePermission("facility.manage")
  deleteAvailability(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("availabilityId") availabilityId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.clinic.deleteAvailability(principal, id, availabilityId, meta(ip, userAgent)),
    );
  }

  @Post(":id/exceptions")
  @RequirePermission("facility.manage")
  addException(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(practitionerExceptionInputSchema, body);
    return run(() => this.clinic.addException(principal, id, input, meta(ip, userAgent)));
  }

  @Delete(":id/exceptions/:exceptionId")
  @HttpCode(200)
  @RequirePermission("facility.manage")
  deleteException(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("exceptionId") exceptionId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.clinic.deleteException(principal, id, exceptionId, meta(ip, userAgent)));
  }

  @Put(":id/capacity-rules")
  @RequirePermission("facility.manage")
  setCapacityRule(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(capacityRuleInputSchema, body);
    return run(() => this.clinic.setCapacityRule(principal, id, input, meta(ip, userAgent)));
  }

  @Get(":id/availability-slots")
  @RequirePermission("appointments.manage", "query.facilityId")
  availabilitySlots(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(availabilitySlotsQuerySchema, query);
    return run(() => this.clinic.availabilitySlots(principal, id, input));
  }
}
