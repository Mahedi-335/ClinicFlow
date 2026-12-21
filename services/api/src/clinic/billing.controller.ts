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
  invoiceAdjustmentSchema,
  invoiceCreateSchema,
  invoiceListQuerySchema,
  invoiceUpdateSchema,
  invoiceVoidSchema,
  paymentCreateSchema,
  refundDecisionSchema,
  refundRequestSchema,
  serviceCatalogCreateSchema,
  serviceCatalogListQuerySchema,
  serviceCatalogUpdateSchema,
} from "@clinicflow/shared";
import type { Principal, RequestMeta } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal } from "../auth/auth.guard";
import { parseBody } from "../auth/validate";
import { BillingService } from "./billing.service";
import { ClinicError } from "./clinic.service";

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
 * Billing endpoints: service catalog, server-calculated invoices,
 * partial payments, refund approval, receipt data. Permissions are
 * enforced in BillingService (facility-scoped where applicable);
 * receptionist has no billing permission in the frozen role map.
 */
@ApiTags("billing")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller("billing")
export class BillingController {
  constructor(@Inject(BillingService) private readonly billing: BillingService) {}

  @Post("services")
  createService(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(serviceCatalogCreateSchema, body);
    return run(() => this.billing.createCatalogItem(principal, input, meta(ip, userAgent)));
  }

  @Get("services")
  listServices(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(serviceCatalogListQuerySchema, query);
    return run(() => this.billing.listCatalogItems(principal, input));
  }

  @Patch("services/:id")
  @HttpCode(200)
  updateService(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(serviceCatalogUpdateSchema, body);
    return run(() => this.billing.updateCatalogItem(principal, id, input, meta(ip, userAgent)));
  }

  @Post("invoices")
  createInvoice(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(invoiceCreateSchema, body);
    return run(() => this.billing.createInvoice(principal, input, meta(ip, userAgent)));
  }

  @Get("invoices")
  listInvoices(
    @CurrentPrincipal() principal: Principal,
    @Query() query: Record<string, unknown>,
  ): Promise<unknown> {
    const input = parseBody(invoiceListQuerySchema, query);
    return run(() => this.billing.listInvoices(principal, input));
  }

  @Get("invoices/:id")
  getInvoice(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.billing.getInvoice(principal, id));
  }

  @Patch("invoices/:id")
  @HttpCode(200)
  updateInvoice(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(invoiceUpdateSchema, body);
    return run(() => this.billing.updateInvoiceDraft(principal, id, input, meta(ip, userAgent)));
  }

  @Post("invoices/:id/issue")
  @HttpCode(200)
  issueInvoice(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    return run(() => this.billing.issueInvoice(principal, id, meta(ip, userAgent)));
  }

  @Post("invoices/:id/void")
  @HttpCode(200)
  voidInvoice(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(invoiceVoidSchema, body);
    return run(() => this.billing.voidInvoice(principal, id, input, meta(ip, userAgent)));
  }

  @Post("invoices/:id/adjustments")
  createAdjustment(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(invoiceAdjustmentSchema, body);
    return run(() => this.billing.addAdjustment(principal, id, input, meta(ip, userAgent)));
  }

  @Post("invoices/:id/payments")
  recordPayment(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
    @Headers("idempotency-key") idempotencyKey?: string,
  ): Promise<unknown> {
    const input = parseBody(paymentCreateSchema, body);
    return run(() =>
      this.billing.recordPayment(
        principal,
        id,
        { ...input, idempotencyKey: input.idempotencyKey ?? idempotencyKey },
        meta(ip, userAgent),
      ),
    );
  }

  @Get("invoices/:id/receipt")
  receipt(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.billing.receiptData(principal, id));
  }

  @Post("invoices/:id/refunds")
  requestRefund(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
    @Headers("idempotency-key") idempotencyKey?: string,
  ): Promise<unknown> {
    const input = parseBody(refundRequestSchema, body);
    return run(() =>
      this.billing.requestRefund(
        principal,
        id,
        { ...input, idempotencyKey: input.idempotencyKey ?? idempotencyKey },
        meta(ip, userAgent),
      ),
    );
  }

  @Get("invoices/:id/refunds")
  listRefunds(@CurrentPrincipal() principal: Principal, @Param("id") id: string): Promise<unknown> {
    return run(() => this.billing.listRefunds(principal, id));
  }

  @Post("refunds/:refundId/approve")
  @HttpCode(200)
  approveRefund(
    @CurrentPrincipal() principal: Principal,
    @Param("refundId") refundId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(refundDecisionSchema, body ?? {});
    return run(() => this.billing.approveRefund(principal, refundId, input, meta(ip, userAgent)));
  }

  @Post("refunds/:refundId/reject")
  @HttpCode(200)
  rejectRefund(
    @CurrentPrincipal() principal: Principal,
    @Param("refundId") refundId: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(refundDecisionSchema, body ?? {});
    return run(() => this.billing.rejectRefund(principal, refundId, input, meta(ip, userAgent)));
  }
}
