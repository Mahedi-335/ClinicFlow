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
  diagnosticCancelSchema,
  diagnosticCatalogCreateSchema,
  diagnosticCatalogListQuerySchema,
  diagnosticCatalogUpdateSchema,
  diagnosticOrderCreateSchema,
  diagnosticOrderListQuerySchema,
  diagnosticResultAmendSchema,
  diagnosticResultEnterSchema,
  specimenCollectSchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { ClinicError } from "./clinic.service";
import { DiagnosticsService } from "./diagnostics.service";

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
 * Diagnostics endpoints: catalog, orders, specimen flow, result
 * entry (diagnostics.result.enter) separate from authorization
 * (diagnostics.result.authorize, different user enforced).
 */
@ApiTags("diagnostics")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("diagnostics")
export class DiagnosticsController {
  constructor(@Inject(DiagnosticsService) private readonly diagnostics: DiagnosticsService) {}

  @Post("catalog")
  createCatalog(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(diagnosticCatalogCreateSchema, body);
    return run(() => this.diagnostics.createCatalogItem(principal, input, meta(ip, userAgent)));
  }

  @Get("catalog")
  listCatalog(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(diagnosticCatalogListQuerySchema, query);
    return run(() => this.diagnostics.listCatalogItems(principal, input));
  }

  @Patch("catalog/:id")
  @HttpCode(200)
  updateCatalog(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(diagnosticCatalogUpdateSchema, body);
    return run(() => this.diagnostics.updateCatalogItem(principal, id, input, meta(ip, userAgent)));
  }

  @Post("orders")
  createOrder(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(diagnosticOrderCreateSchema, body);
    return run(() => this.diagnostics.createOrder(principal, input, meta(ip, userAgent)));
  }

  @Get("orders")
  listOrders(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(diagnosticOrderListQuerySchema, query);
    return run(() => this.diagnostics.listOrders(principal, input));
  }

  @Get("orders/:id")
  getOrder(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.diagnostics.getOrder(principal, id, meta(ip, userAgent)));
  }

  @Post("orders/:id/cancel")
  @HttpCode(200)
  cancelOrder(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(diagnosticCancelSchema, body);
    return run(() => this.diagnostics.cancelOrder(principal, id, input, meta(ip, userAgent)));
  }

  @Post("order-items/:itemId/collect")
  @HttpCode(200)
  collect(
    @CurrentPrincipal() principal: Principal,
    @Param("itemId") itemId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(specimenCollectSchema, body);
    return run(() =>
      this.diagnostics.collectSpecimen(principal, itemId, input, meta(ip, userAgent)),
    );
  }

  @Post("order-items/:itemId/processing")
  @HttpCode(200)
  processing(
    @CurrentPrincipal() principal: Principal,
    @Param("itemId") itemId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.diagnostics.startProcessing(principal, itemId, meta(ip, userAgent)));
  }

  @Post("order-items/:itemId/result")
  enterResult(
    @CurrentPrincipal() principal: Principal,
    @Param("itemId") itemId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(diagnosticResultEnterSchema, body);
    return run(() => this.diagnostics.enterResult(principal, itemId, input, meta(ip, userAgent)));
  }

  @Post("order-items/:itemId/cancel")
  @HttpCode(200)
  cancelItem(
    @CurrentPrincipal() principal: Principal,
    @Param("itemId") itemId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(diagnosticCancelSchema, body);
    return run(() => this.diagnostics.cancelItem(principal, itemId, input, meta(ip, userAgent)));
  }

  @Get("order-items/:itemId/results")
  resultVersions(
    @CurrentPrincipal() principal: Principal,
    @Param("itemId") itemId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.diagnostics.listResultVersions(principal, itemId, meta(ip, userAgent)));
  }

  @Post("results/:resultId/authorize")
  @HttpCode(200)
  authorize(
    @CurrentPrincipal() principal: Principal,
    @Param("resultId") resultId: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.diagnostics.authorizeResult(principal, resultId, meta(ip, userAgent)));
  }

  @Post("results/:resultId/amend")
  @HttpCode(200)
  amend(
    @CurrentPrincipal() principal: Principal,
    @Param("resultId") resultId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(diagnosticResultAmendSchema, body);
    return run(() => this.diagnostics.amendResult(principal, resultId, input, meta(ip, userAgent)));
  }
}
