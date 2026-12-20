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
  auditSearchQuerySchema,
  dashboardQuerySchema,
  dataExportDecisionSchema,
  dataExportRequestSchema,
  exportJobCreateSchema,
  reportQuerySchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { ClinicError } from "./clinic.service";
import { ReportsService } from "./reports.service";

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

/** Dashboard, reports, async export jobs, audit search, data export. */
@ApiTags("reports")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller()
export class ReportsController {
  constructor(@Inject(ReportsService) private readonly reports: ReportsService) {}

  @Get("dashboard")
  dashboard(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(dashboardQuerySchema, query);
    return run(() => this.reports.dashboard(principal, input));
  }

  @Get("reports/revenue")
  revenue(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(reportQuerySchema, query);
    return run(() => this.reports.report(principal, "revenue", input));
  }

  @Get("reports/no-show")
  noShow(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(reportQuerySchema, query);
    return run(() => this.reports.report(principal, "no_show", input));
  }

  @Get("reports/workload")
  workload(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(reportQuerySchema, query);
    return run(() => this.reports.report(principal, "workload", input));
  }

  @Get("reports/queue-wait")
  queueWait(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(reportQuerySchema, query);
    return run(() => this.reports.report(principal, "queue_wait", input));
  }

  @Post("reports/exports")
  createExport(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(exportJobCreateSchema, body);
    return run(() => this.reports.createExportJob(principal, input, meta(ip, userAgent)));
  }

  @Get("reports/exports")
  listExports(@CurrentPrincipal() principal: Principal): Promise<unknown> {
    return run(() => this.reports.listExportJobs(principal));
  }

  @Post("reports/exports/:id/process")
  @HttpCode(200)
  processExport(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.reports.processExportJob(principal, id, meta(ip, userAgent)));
  }

  @Get("reports/exports/:id/download")
  downloadExport(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.reports.downloadExportJob(principal, id, meta(ip, userAgent)));
  }

  @Get("audit")
  searchAudit(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(auditSearchQuerySchema, query);
    return run(() => this.reports.searchAudit(principal, input));
  }

  @Post("data-exports")
  createDataExport(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(dataExportRequestSchema, body);
    return run(() => this.reports.createDataExportRequest(principal, input, meta(ip, userAgent)));
  }

  @Get("data-exports")
  listDataExports(@CurrentPrincipal() principal: Principal): Promise<unknown> {
    return run(() => this.reports.listDataExportRequests(principal));
  }

  @Post("data-exports/:id/approve")
  @HttpCode(200)
  approveDataExport(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(dataExportDecisionSchema, body ?? {});
    return run(() =>
      this.reports.decideDataExportRequest(principal, id, true, input, meta(ip, userAgent)),
    );
  }

  @Post("data-exports/:id/reject")
  @HttpCode(200)
  rejectDataExport(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(dataExportDecisionSchema, body ?? {});
    return run(() =>
      this.reports.decideDataExportRequest(principal, id, false, input, meta(ip, userAgent)),
    );
  }

  @Get("data-exports/:id/download")
  downloadDataExport(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.reports.downloadDataExport(principal, id, meta(ip, userAgent)));
  }
}
