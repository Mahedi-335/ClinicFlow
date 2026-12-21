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
  Query,
  Res,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  allergyInputSchema,
  conditionInputSchema,
  medicalHistoryInputSchema,
  patientContactInputSchema,
  patientCreateSchema,
  patientDocumentUploadSchema,
  patientIdentifierInputSchema,
  patientSearchQuerySchema,
  patientUpdateSchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal, RequirePermission } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { ClinicError, ClinicService } from "./clinic.service";
import { DOCUMENT_STORAGE, verifyDownloadToken, type DocumentStorage } from "./storage";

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
 * Patients. Registration/search/profile basics need patients.*;
 * clinical sub-resources need encounters.read (read) or
 * encounters.create (write) so receptionist/billing never see
 * allergies, conditions, history or clinical documents.
 *
 * The patient registry is organization-level (no facility column),
 * so these routes accept an optional facilityId (body on writes,
 * query on reads/deletes): a facility-scoped grant works for its
 * own facility, never for another, and a single-facility grant
 * implies its facility when none is sent. See
 * resolvePermissionScope in auth.service.
 */
@ApiTags("patients")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("patients")
export class PatientsController {
  constructor(@Inject(ClinicService) private readonly clinic: ClinicService) {}

  @Post()
  @RequirePermission("patients.create", "body.facilityId", { facilityOptional: true })
  create(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(patientCreateSchema, body);
    return run(() => this.clinic.registerPatient(principal, input, meta(ip, userAgent)));
  }

  @Get()
  @RequirePermission("patients.read", "query.facilityId", { facilityOptional: true })
  search(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(patientSearchQuerySchema, query);
    return run(() =>
      this.clinic.searchPatients(principal, input.query, input.page, input.pageSize),
    );
  }

  @Get(":id")
  @RequirePermission("patients.read", "query.facilityId", { facilityOptional: true })
  profile(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.clinic.getPatientProfile(principal, id, meta(ip, userAgent)));
  }

  @Patch(":id")
  @RequirePermission("patients.update", "body.facilityId", { facilityOptional: true })
  update(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(patientUpdateSchema, body);
    return run(() => this.clinic.updatePatient(principal, id, input, meta(ip, userAgent)));
  }

  @Post(":id/contacts")
  @RequirePermission("patients.update", "body.facilityId", { facilityOptional: true })
  addContact(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(patientContactInputSchema, body);
    return run(() => this.clinic.addContact(principal, id, input, meta(ip, userAgent)));
  }

  @Delete(":id/contacts/:contactId")
  @HttpCode(200)
  @RequirePermission("patients.update", "query.facilityId", { facilityOptional: true })
  deleteContact(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("contactId") contactId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.clinic.deleteContact(principal, id, contactId, meta(ip, userAgent)));
  }

  @Post(":id/identifiers")
  @RequirePermission("patients.update", "body.facilityId", { facilityOptional: true })
  addIdentifier(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(patientIdentifierInputSchema, body);
    return run(() => this.clinic.addIdentifier(principal, id, input, meta(ip, userAgent)));
  }

  @Delete(":id/identifiers/:identifierId")
  @HttpCode(200)
  @RequirePermission("patients.update", "query.facilityId", { facilityOptional: true })
  deleteIdentifier(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("identifierId") identifierId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.clinic.deleteIdentifier(principal, id, identifierId, meta(ip, userAgent)),
    );
  }

  @Get(":id/clinical")
  @RequirePermission("encounters.read", "query.facilityId", { facilityOptional: true })
  clinical(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.clinic.getClinical(principal, id, meta(ip, userAgent)));
  }

  @Post(":id/allergies")
  @RequirePermission("encounters.create", "body.facilityId", { facilityOptional: true })
  addAllergy(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(allergyInputSchema, body);
    return run(() => this.clinic.addAllergy(principal, id, input, meta(ip, userAgent)));
  }

  @Post(":id/conditions")
  @RequirePermission("encounters.create", "body.facilityId", { facilityOptional: true })
  addCondition(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(conditionInputSchema, body);
    return run(() => this.clinic.addCondition(principal, id, input, meta(ip, userAgent)));
  }

  @Post(":id/medical-history")
  @RequirePermission("encounters.create", "body.facilityId", { facilityOptional: true })
  addMedicalHistory(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(medicalHistoryInputSchema, body);
    return run(() => this.clinic.addMedicalHistory(principal, id, input, meta(ip, userAgent)));
  }

  @Post(":id/documents")
  @RequirePermission("patients.read", "body.facilityId", { facilityOptional: true })
  uploadDocument(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(patientDocumentUploadSchema, body);
    return run(() => this.clinic.uploadDocument(principal, id, input, meta(ip, userAgent)));
  }

  @Get(":id/documents")
  @RequirePermission("patients.read", "query.facilityId", { facilityOptional: true })
  listDocuments(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
  ): Promise<unknown> {
    return run(() => this.clinic.listDocuments(principal, id));
  }

  @Get(":id/documents/:documentId/download-url")
  @RequirePermission("patients.read", "query.facilityId", { facilityOptional: true })
  downloadUrl(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Param("documentId") documentId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() =>
      this.clinic.documentDownloadUrl(principal, id, documentId, meta(ip, userAgent)),
    );
  }
}

/**
 * Signed-token download endpoint for the memory/dev storage store.
 * The token is HMAC-signed and expires in minutes, like an S3
 * presigned URL; with S3 storage downloads go straight to the
 * bucket and this endpoint is unused.
 */
@ApiTags("patient-documents")
@Controller("patient-documents")
export class PatientDocumentsController {
  constructor(@Inject(DOCUMENT_STORAGE) private readonly storage: DocumentStorage) {}

  @Get("download/:token")
  async download(
    @Param("token") token: string,
    @Res()
    response: {
      status: (code: number) => { send: (body: unknown) => void };
      setHeader: (name: string, value: string) => void;
      send: (body: Buffer) => void;
    },
  ): Promise<void> {
    const payload = verifyDownloadToken(token);
    if (!payload || !this.storage.get) {
      response.status(404).send({ message: "document not found or link expired" });
      return;
    }
    const bytes = await this.storage.get(payload.key);
    if (!bytes) {
      response.status(404).send({ message: "document not found or link expired" });
      return;
    }
    response.setHeader("content-disposition", "attachment");
    response.setHeader("cache-control", "private, no-store");
    response.send(bytes);
  }
}
