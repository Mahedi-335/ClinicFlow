import { randomUUID } from "node:crypto";
import type {
  DiagnosticCancelInput,
  DiagnosticCatalogCreateInput,
  DiagnosticCatalogListQuery,
  DiagnosticCatalogUpdateInput,
  DiagnosticOrderCreateInput,
  DiagnosticOrderListQuery,
  DiagnosticResultAmendInput,
  DiagnosticResultEnterInput,
  Permission,
  SpecimenCollectInput,
} from "@clinicflow/shared";
import { principalHasPermission, type Principal, type RequestMeta } from "../auth/auth.service";
import { ClinicError } from "./clinic.service";
import {
  auditClinical,
  requireAnyClinicalPermission,
  requireClinicalPermission,
} from "./consultation.service";
import {
  ClinicStoreConflict,
  type ClinicStore,
  type DiagnosticCatalogRecord,
  type DiagnosticOrderItemRecord,
  type DiagnosticOrderRecord,
  type DiagnosticResultRecord,
  type DiagnosticStatus,
} from "./store";

/**
 * Phase 6: diagnostics.
 *
 * Rules locked here (PRD):
 * - Result entry and result authorization are separate permissions
 *   held by separate people: the authorizer must not be the user
 *   who entered the result (technicians cannot authorize their own
 *   results). This applies to owners too; there is no silent
 *   self-authorization path.
 * - An authorized result is never overwritten. Amendment inserts a
 *   new authorized version with a reason; the original stays
 *   retrievable in the version history.
 * - A critical flag creates a pending notification record for the
 *   ordering practitioner. Sending is Phase 7; nothing is sent here.
 * - Receptionist and billing have no diagnostics permissions:
 *   403 on orders and results. Billing reads prices from the
 *   catalog/order items in Phase 7, never result values.
 */

const ORDER_READ_PERMISSIONS: Permission[] = [
  "diagnostics.order",
  "diagnostics.result.enter",
  "diagnostics.result.authorize",
  "encounters.read",
];

export function deriveOrderStatus(items: DiagnosticOrderItemRecord[]): DiagnosticStatus {
  const active = items.filter((item) => item.status !== "cancelled");
  if (active.length === 0) return "cancelled";
  if (active.every((item) => item.status === "reviewed")) return "reviewed";
  if (active.every((item) => ["completed", "reviewed"].includes(item.status))) {
    return "completed";
  }
  if (active.some((item) => ["processing", "completed", "reviewed"].includes(item.status))) {
    return "processing";
  }
  if (active.some((item) => item.status === "collected")) return "collected";
  return "ordered";
}

export class DiagnosticsService {
  constructor(private readonly store: ClinicStore) {}

  private publicCatalog(item: DiagnosticCatalogRecord): Record<string, unknown> {
    return {
      id: item.id,
      code: item.code,
      name: item.name,
      category: item.category,
      specimenType: item.specimenType,
      priceMinor: item.priceMinor,
      currency: item.currency,
      referenceRange: item.referenceRange,
      turnaroundHours: item.turnaroundHours,
      status: item.status,
      createdAt: item.createdAt,
      updatedAt: item.updatedAt,
    };
  }

  private publicResult(result: DiagnosticResultRecord): Record<string, unknown> {
    return {
      id: result.id,
      orderItemId: result.orderItemId,
      patientId: result.patientId,
      resultStatus: result.resultStatus,
      value: result.value,
      numericValue: result.numericValue,
      unit: result.unit,
      referenceRange: result.referenceRange,
      flag: result.flag,
      interpretation: result.interpretation,
      enteredByUserId: result.enteredByUserId,
      enteredAt: result.enteredAt,
      authorizedByUserId: result.authorizedByUserId,
      authorizedAt: result.authorizedAt,
      supersedesId: result.supersedesId,
      amendmentReason: result.amendmentReason,
      resultVersion: result.resultVersion,
      version: result.version,
      createdAt: result.createdAt,
      updatedAt: result.updatedAt,
    };
  }

  private async publicOrder(
    tx: ClinicStore,
    principal: Principal,
    order: DiagnosticOrderRecord,
    includeResults: boolean,
  ): Promise<Record<string, unknown>> {
    const [patient, items] = await Promise.all([
      tx.findPatient(principal.organizationId, order.patientId),
      tx.listDiagnosticOrderItems(principal.organizationId, order.id),
    ]);
    const canSeeIndication =
      principalHasPermission(principal, "encounters.read", order.facilityId) ||
      principalHasPermission(principal, "diagnostics.order", order.facilityId);
    const publicItems = [];
    for (const item of items) {
      const catalog = await tx.findDiagnosticCatalogItem(
        principal.organizationId,
        item.catalogItemId,
      );
      const result = includeResults
        ? await tx.findCurrentResultForItem(principal.organizationId, item.id)
        : null;
      publicItems.push({
        id: item.id,
        catalogItemId: item.catalogItemId,
        code: catalog?.code ?? null,
        name: catalog?.name ?? null,
        category: catalog?.category ?? null,
        specimenType: catalog?.specimenType ?? null,
        status: item.status,
        priceMinor: item.priceMinor,
        currency: item.currency,
        specimenId: item.specimenId,
        collectedByUserId: item.collectedByUserId,
        collectedAt: item.collectedAt,
        processingAt: item.processingAt,
        completedAt: item.completedAt,
        cancelReason: item.cancelReason,
        result: result ? this.publicResult(result) : null,
      });
    }
    return {
      id: order.id,
      facilityId: order.facilityId,
      patientId: order.patientId,
      patientName: patient?.fullName ?? null,
      patientNumber: patient?.patientNumber ?? null,
      encounterId: order.encounterId,
      practitionerId: order.practitionerId,
      status: order.status,
      priority: order.priority,
      clinicalIndication: canSeeIndication ? order.clinicalIndication : null,
      cancelReason: order.cancelReason,
      totalPriceMinor: items
        .filter((item) => item.status !== "cancelled")
        .reduce((sum, item) => sum + item.priceMinor, 0),
      items: publicItems,
      version: order.version,
      createdAt: order.createdAt,
      updatedAt: order.updatedAt,
    };
  }

  private async loadOrder(
    tx: ClinicStore,
    principal: Principal,
    orderId: string,
    permissions: Permission[],
  ): Promise<DiagnosticOrderRecord> {
    const order = await tx.findDiagnosticOrder(principal.organizationId, orderId);
    if (!order) throw new ClinicError(404, "diagnostic order not found");
    requireAnyClinicalPermission(principal, permissions, order.facilityId);
    return order;
  }

  private async loadItem(
    tx: ClinicStore,
    principal: Principal,
    itemId: string,
    permissions: Permission[],
  ): Promise<{ item: DiagnosticOrderItemRecord; order: DiagnosticOrderRecord }> {
    const item = await tx.findDiagnosticOrderItem(principal.organizationId, itemId);
    if (!item) throw new ClinicError(404, "diagnostic order item not found");
    const order = await tx.findDiagnosticOrder(principal.organizationId, item.orderId);
    if (!order) throw new ClinicError(404, "diagnostic order not found");
    requireAnyClinicalPermission(principal, permissions, order.facilityId);
    return { item, order };
  }

  private async refreshOrderStatus(
    tx: ClinicStore,
    principal: Principal,
    order: DiagnosticOrderRecord,
  ): Promise<DiagnosticOrderRecord> {
    const items = await tx.listDiagnosticOrderItems(principal.organizationId, order.id);
    const status = deriveOrderStatus(items);
    if (status === order.status) return order;
    return (
      (await tx.updateDiagnosticOrder(principal.organizationId, order.id, { status })) ?? order
    );
  }

  private async notifyCritical(
    tx: ClinicStore,
    principal: Principal,
    order: DiagnosticOrderRecord,
    item: DiagnosticOrderItemRecord,
    result: DiagnosticResultRecord,
  ): Promise<void> {
    const [catalog, practitioner, patient] = await Promise.all([
      tx.findDiagnosticCatalogItem(principal.organizationId, item.catalogItemId),
      order.practitionerId
        ? tx.findPractitioner(principal.organizationId, order.practitionerId)
        : Promise.resolve(null),
      tx.findPatient(principal.organizationId, order.patientId),
    ]);
    await tx.createNotification({
      id: randomUUID(),
      organizationId: principal.organizationId,
      facilityId: order.facilityId,
      recipientUserId: practitioner?.userId ?? null,
      patientId: order.patientId,
      channel: "in_app",
      status: "pending",
      templateCode: "diagnostic_result_critical",
      title: "Critical diagnostic result",
      body: `Critical result for ${catalog?.name ?? "diagnostic test"} (${patient?.patientNumber ?? "patient"}). Open ClinicFlow to review.`,
      payload: {
        orderId: order.id,
        orderItemId: item.id,
        resultId: result.id,
        catalogCode: catalog?.code ?? null,
        practitionerId: order.practitionerId,
      },
      scheduledAt: null,
      dedupeKey: `critical-result:${result.id}`,
      createdAt: new Date(),
    });
  }

  /* Catalog -------------------------------------------------------- */

  async createCatalogItem(
    principal: Principal,
    input: DiagnosticCatalogCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireAnyClinicalPermission(principal, ["diagnostics.order", "facility.manage"], null, {
      impliedFacilityScope: true,
    });
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const now = new Date();
      const item: DiagnosticCatalogRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        code: input.code.toUpperCase(),
        name: input.name,
        category: input.category ?? null,
        specimenType: input.specimenType ?? null,
        priceMinor: input.priceMinor,
        currency: input.currency,
        referenceRange: input.referenceRange ?? null,
        turnaroundHours: input.turnaroundHours ?? null,
        status: "active",
        createdAt: now,
        updatedAt: now,
      };
      try {
        await tx.createDiagnosticCatalogItem(item);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) {
          throw new ClinicError(409, error.message, { code: "catalog_code_exists" });
        }
        throw error;
      }
      await auditClinical(
        tx,
        principal,
        {
          action: "diagnostic_catalog.created",
          entityType: "diagnostic_catalog_item",
          entityId: item.id,
          after: { code: item.code, priceMinor: item.priceMinor },
        },
        meta,
      );
      return { catalogItem: this.publicCatalog(item) };
    });
  }

  async listCatalogItems(
    principal: Principal,
    query: DiagnosticCatalogListQuery,
  ): Promise<Record<string, unknown>> {
    requireAnyClinicalPermission(
      principal,
      [
        "diagnostics.order",
        "diagnostics.result.enter",
        "diagnostics.result.authorize",
        "encounters.read",
        "billing.create",
        "facility.manage",
      ],
      null,
      { impliedFacilityScope: true },
    );
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const items = await tx.listDiagnosticCatalogItems({
        organizationId: principal.organizationId,
        query: query.query,
        status: query.status,
      });
      return { items: items.map((item) => this.publicCatalog(item)) };
    });
  }

  async updateCatalogItem(
    principal: Principal,
    catalogItemId: string,
    input: DiagnosticCatalogUpdateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireAnyClinicalPermission(principal, ["diagnostics.order", "facility.manage"], null, {
      impliedFacilityScope: true,
    });
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const existing = await tx.findDiagnosticCatalogItem(principal.organizationId, catalogItemId);
      if (!existing) throw new ClinicError(404, "diagnostic catalog item not found");
      const patch: Partial<DiagnosticCatalogRecord> = {};
      if ("name" in input && input.name !== undefined) patch.name = input.name;
      if ("category" in input) patch.category = input.category ?? null;
      if ("specimenType" in input) patch.specimenType = input.specimenType ?? null;
      if ("priceMinor" in input && input.priceMinor !== undefined) {
        patch.priceMinor = input.priceMinor;
      }
      if ("currency" in input && input.currency !== undefined) patch.currency = input.currency;
      if ("referenceRange" in input) patch.referenceRange = input.referenceRange ?? null;
      if ("turnaroundHours" in input) patch.turnaroundHours = input.turnaroundHours ?? null;
      if ("status" in input && input.status !== undefined) patch.status = input.status;
      const updated =
        (await tx.updateDiagnosticCatalogItem(principal.organizationId, catalogItemId, patch)) ??
        existing;
      await auditClinical(
        tx,
        principal,
        {
          action: "diagnostic_catalog.updated",
          entityType: "diagnostic_catalog_item",
          entityId: catalogItemId,
          after: { code: existing.code, fields: Object.keys(patch) },
        },
        meta,
      );
      return { catalogItem: this.publicCatalog(updated) };
    });
  }

  /* Orders --------------------------------------------------------- */

  async createOrder(
    principal: Principal,
    input: DiagnosticOrderCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      let facilityId: string;
      let patientId: string;
      let practitionerId: string | null = input.practitionerId ?? null;
      let encounterId: string | null = null;
      if (input.encounterId) {
        const encounter = await tx.findEncounter(principal.organizationId, input.encounterId);
        if (!encounter) throw new ClinicError(404, "encounter not found");
        requireClinicalPermission(principal, "diagnostics.order", encounter.facilityId);
        if (encounter.status === "cancelled") {
          throw new ClinicError(409, "cannot order diagnostics on a cancelled encounter");
        }
        facilityId = encounter.facilityId;
        patientId = encounter.patientId;
        practitionerId = practitionerId ?? encounter.practitionerId;
        encounterId = encounter.id;
      } else {
        facilityId = input.facilityId!;
        patientId = input.patientId!;
        requireClinicalPermission(principal, "diagnostics.order", facilityId);
        const [facility, patient] = await Promise.all([
          tx.findFacility(principal.organizationId, facilityId),
          tx.findPatient(principal.organizationId, patientId),
        ]);
        if (!facility) throw new ClinicError(404, "facility not found");
        if (!patient) throw new ClinicError(404, "patient not found");
      }
      if (practitionerId) {
        const practitioner = await tx.findPractitioner(principal.organizationId, practitionerId);
        if (!practitioner) throw new ClinicError(404, "practitioner not found");
      }
      const catalogItems: DiagnosticCatalogRecord[] = [];
      for (const catalogItemId of [...new Set(input.catalogItemIds)]) {
        const catalogItem = await tx.findDiagnosticCatalogItem(
          principal.organizationId,
          catalogItemId,
        );
        if (!catalogItem) {
          throw new ClinicError(404, "diagnostic catalog item not found", { catalogItemId });
        }
        if (catalogItem.status !== "active") {
          throw new ClinicError(409, `diagnostic test ${catalogItem.code} is not active`, {
            code: "catalog_item_inactive",
            catalogItemId,
          });
        }
        catalogItems.push(catalogItem);
      }
      const now = new Date();
      const order: DiagnosticOrderRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId,
        patientId,
        encounterId,
        practitionerId,
        orderedByUserId: principal.userId,
        status: "ordered",
        priority: input.priority,
        clinicalIndication: input.clinicalIndication ?? null,
        cancelReason: null,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      const items: DiagnosticOrderItemRecord[] = catalogItems.map((catalogItem) => ({
        id: randomUUID(),
        organizationId: principal.organizationId,
        orderId: order.id,
        catalogItemId: catalogItem.id,
        status: "ordered",
        priceMinor: catalogItem.priceMinor,
        currency: catalogItem.currency,
        specimenId: null,
        collectedByUserId: null,
        collectedAt: null,
        processingAt: null,
        completedAt: null,
        cancelReason: null,
        version: 1,
        createdAt: now,
        updatedAt: now,
      }));
      await tx.createDiagnosticOrder(order, items);
      await auditClinical(
        tx,
        principal,
        {
          facilityId,
          action: "diagnostic_order.created",
          entityType: "diagnostic_order",
          entityId: order.id,
          after: {
            patientId,
            encounterId,
            priority: order.priority,
            codes: catalogItems.map((c) => c.code),
          },
        },
        meta,
      );
      return { order: await this.publicOrder(tx, principal, order, true) };
    });
  }

  async listOrders(
    principal: Principal,
    query: DiagnosticOrderListQuery,
  ): Promise<Record<string, unknown>> {
    requireAnyClinicalPermission(principal, ORDER_READ_PERMISSIONS, query.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const orders = await tx.listDiagnosticOrders({
        organizationId: principal.organizationId,
        patientId: query.patientId,
        encounterId: query.encounterId,
        facilityId: query.facilityId,
        status: query.status,
      });
      const items = [];
      for (const order of orders) {
        items.push(await this.publicOrder(tx, principal, order, false));
      }
      return { items };
    });
  }

  async getOrder(
    principal: Principal,
    orderId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const order = await this.loadOrder(tx, principal, orderId, ORDER_READ_PERMISSIONS);
      const items = await tx.listDiagnosticOrderItems(principal.organizationId, order.id);
      let hasResult = false;
      for (const item of items) {
        if (await tx.findCurrentResultForItem(principal.organizationId, item.id)) {
          hasResult = true;
        }
      }
      if (hasResult) {
        await auditClinical(
          tx,
          principal,
          {
            facilityId: order.facilityId,
            action: "diagnostic_result.read",
            entityType: "diagnostic_order",
            entityId: order.id,
            after: { patientId: order.patientId },
          },
          meta,
        );
      }
      return { order: await this.publicOrder(tx, principal, order, true) };
    });
  }

  async cancelOrder(
    principal: Principal,
    orderId: string,
    input: DiagnosticCancelInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const order = await this.loadOrder(tx, principal, orderId, ["diagnostics.order"]);
      const items = await tx.listDiagnosticOrderItems(principal.organizationId, order.id);
      if (items.some((item) => ["completed", "reviewed"].includes(item.status))) {
        throw new ClinicError(409, "order has completed items and cannot be cancelled as a whole", {
          code: "order_partially_completed",
        });
      }
      for (const item of items) {
        if (item.status !== "cancelled") {
          await tx.updateDiagnosticOrderItem(principal.organizationId, item.id, {
            status: "cancelled",
            cancelReason: input.reason,
          });
        }
      }
      const cancelled =
        (await tx.updateDiagnosticOrder(principal.organizationId, order.id, {
          status: "cancelled",
          cancelReason: input.reason,
        })) ?? order;
      await auditClinical(
        tx,
        principal,
        {
          facilityId: order.facilityId,
          action: "diagnostic_order.cancelled",
          entityType: "diagnostic_order",
          entityId: order.id,
          after: { reason: input.reason },
        },
        meta,
      );
      return { order: await this.publicOrder(tx, principal, cancelled, true) };
    });
  }

  async cancelItem(
    principal: Principal,
    itemId: string,
    input: DiagnosticCancelInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const { item, order } = await this.loadItem(tx, principal, itemId, [
        "diagnostics.order",
        "diagnostics.result.enter",
      ]);
      if (["completed", "reviewed", "cancelled"].includes(item.status)) {
        throw new ClinicError(409, `cannot cancel a ${item.status} diagnostic item`, {
          code: "invalid_diagnostic_transition",
          from: item.status,
        });
      }
      await tx.updateDiagnosticOrderItem(principal.organizationId, item.id, {
        status: "cancelled",
        cancelReason: input.reason,
      });
      const refreshed = await this.refreshOrderStatus(tx, principal, order);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: order.facilityId,
          action: "diagnostic_order.item_cancelled",
          entityType: "diagnostic_order_item",
          entityId: item.id,
          after: { orderId: order.id, reason: input.reason },
        },
        meta,
      );
      return { order: await this.publicOrder(tx, principal, refreshed, true) };
    });
  }

  /* Specimen flow + results ---------------------------------------- */

  async collectSpecimen(
    principal: Principal,
    itemId: string,
    input: SpecimenCollectInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const { item, order } = await this.loadItem(tx, principal, itemId, [
        "diagnostics.result.enter",
        "diagnostics.order",
      ]);
      if (item.status !== "ordered") {
        throw new ClinicError(409, `specimen cannot be collected from ${item.status}`, {
          code: "invalid_diagnostic_transition",
          from: item.status,
        });
      }
      const now = new Date();
      await tx.updateDiagnosticOrderItem(principal.organizationId, item.id, {
        status: "collected",
        specimenId: input.specimenId,
        collectedByUserId: principal.userId,
        collectedAt: now,
      });
      const refreshed = await this.refreshOrderStatus(tx, principal, order);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: order.facilityId,
          action: "diagnostic_specimen.collected",
          entityType: "diagnostic_order_item",
          entityId: item.id,
          after: { orderId: order.id, specimenId: input.specimenId },
        },
        meta,
      );
      return { order: await this.publicOrder(tx, principal, refreshed, true) };
    });
  }

  async startProcessing(
    principal: Principal,
    itemId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const { item, order } = await this.loadItem(tx, principal, itemId, [
        "diagnostics.result.enter",
      ]);
      if (item.status !== "collected") {
        throw new ClinicError(409, `processing cannot start from ${item.status}`, {
          code: "invalid_diagnostic_transition",
          from: item.status,
        });
      }
      await tx.updateDiagnosticOrderItem(principal.organizationId, item.id, {
        status: "processing",
        processingAt: new Date(),
      });
      const refreshed = await this.refreshOrderStatus(tx, principal, order);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: order.facilityId,
          action: "diagnostic_specimen.processing",
          entityType: "diagnostic_order_item",
          entityId: item.id,
          after: { orderId: order.id },
        },
        meta,
      );
      return { order: await this.publicOrder(tx, principal, refreshed, true) };
    });
  }

  async enterResult(
    principal: Principal,
    itemId: string,
    input: DiagnosticResultEnterInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const { item, order } = await this.loadItem(tx, principal, itemId, [
        "diagnostics.result.enter",
      ]);
      if (!["collected", "processing"].includes(item.status)) {
        throw new ClinicError(
          409,
          item.status === "ordered"
            ? "collect the specimen before entering a result"
            : `result cannot be entered from ${item.status}`,
          { code: "invalid_diagnostic_transition", from: item.status },
        );
      }
      const existing = await tx.findCurrentResultForItem(principal.organizationId, item.id);
      if (existing) {
        throw new ClinicError(409, "a result already exists for this item", {
          code: "result_already_entered",
          resultId: existing.id,
        });
      }
      const catalog = await tx.findDiagnosticCatalogItem(
        principal.organizationId,
        item.catalogItemId,
      );
      const now = new Date();
      const result: DiagnosticResultRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        orderItemId: item.id,
        patientId: order.patientId,
        resultStatus: "entered",
        value: input.value,
        numericValue: input.numericValue ?? null,
        unit: input.unit ?? null,
        referenceRange: input.referenceRange ?? catalog?.referenceRange ?? null,
        flag: input.flag,
        interpretation: input.interpretation ?? null,
        enteredByUserId: principal.userId,
        enteredAt: now,
        authorizedByUserId: null,
        authorizedAt: null,
        supersedesId: null,
        amendmentReason: null,
        resultVersion: 1,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      await tx.createDiagnosticResult(result);
      await tx.updateDiagnosticOrderItem(principal.organizationId, item.id, {
        status: "completed",
        completedAt: now,
      });
      const refreshed = await this.refreshOrderStatus(tx, principal, order);
      if (result.flag === "critical") {
        await this.notifyCritical(tx, principal, order, item, result);
      }
      await auditClinical(
        tx,
        principal,
        {
          facilityId: order.facilityId,
          action: "diagnostic_result.entered",
          entityType: "diagnostic_result",
          entityId: result.id,
          after: { orderId: order.id, orderItemId: item.id, flag: result.flag },
        },
        meta,
      );
      return {
        result: this.publicResult(result),
        order: await this.publicOrder(tx, principal, refreshed, true),
      };
    });
  }

  async authorizeResult(
    principal: Principal,
    resultId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const result = await tx.findDiagnosticResult(principal.organizationId, resultId);
      if (!result) throw new ClinicError(404, "diagnostic result not found");
      const { item, order } = await this.loadItem(tx, principal, result.orderItemId, [
        "diagnostics.result.authorize",
      ]);
      if (result.resultStatus !== "entered") {
        throw new ClinicError(409, `result is already ${result.resultStatus}`, {
          code: "result_not_entered",
        });
      }
      if (result.enteredByUserId === principal.userId) {
        throw new ClinicError(
          403,
          "the user who entered a result cannot authorize it; a different authorized user must review it",
          { code: "result_self_authorization" },
        );
      }
      const now = new Date();
      const authorized =
        (await tx.updateDiagnosticResult(principal.organizationId, result.id, {
          resultStatus: "authorized",
          authorizedByUserId: principal.userId,
          authorizedAt: now,
        })) ?? result;
      await tx.updateDiagnosticOrderItem(principal.organizationId, item.id, {
        status: "reviewed",
      });
      const refreshed = await this.refreshOrderStatus(tx, principal, order);
      await auditClinical(
        tx,
        principal,
        {
          facilityId: order.facilityId,
          action: "diagnostic_result.authorized",
          entityType: "diagnostic_result",
          entityId: result.id,
          after: { orderId: order.id, orderItemId: item.id, flag: result.flag },
        },
        meta,
      );
      return {
        result: this.publicResult(authorized),
        order: await this.publicOrder(tx, principal, refreshed, true),
      };
    });
  }

  /** Amend an authorized result: new authorized version with a
   *  reason; the original stays in the history. */
  async amendResult(
    principal: Principal,
    resultId: string,
    input: DiagnosticResultAmendInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const current = await tx.findDiagnosticResult(principal.organizationId, resultId);
      if (!current) throw new ClinicError(404, "diagnostic result not found");
      const { item, order } = await this.loadItem(tx, principal, current.orderItemId, [
        "diagnostics.result.authorize",
      ]);
      if (current.resultStatus !== "authorized") {
        throw new ClinicError(409, "only an authorized result can be amended", {
          code: "result_not_authorized",
        });
      }
      if (current.enteredByUserId === principal.userId) {
        throw new ClinicError(
          403,
          "the user who entered a result cannot amend its authorized version",
          { code: "result_self_authorization" },
        );
      }
      const now = new Date();
      const amended: DiagnosticResultRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        orderItemId: item.id,
        patientId: order.patientId,
        resultStatus: "authorized",
        value: input.value,
        numericValue: input.numericValue ?? null,
        unit: input.unit ?? current.unit,
        referenceRange: input.referenceRange ?? current.referenceRange,
        flag: input.flag,
        interpretation: input.interpretation ?? current.interpretation,
        enteredByUserId: current.enteredByUserId,
        enteredAt: current.enteredAt,
        authorizedByUserId: principal.userId,
        authorizedAt: now,
        supersedesId: current.id,
        amendmentReason: input.reason,
        resultVersion: current.resultVersion + 1,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      await tx.createDiagnosticResult(amended);
      await tx.updateDiagnosticResult(principal.organizationId, current.id, {
        resultStatus: "superseded",
      });
      if (amended.flag === "critical" && current.flag !== "critical") {
        await this.notifyCritical(tx, principal, order, item, amended);
      }
      await auditClinical(
        tx,
        principal,
        {
          facilityId: order.facilityId,
          action: "diagnostic_result.amended",
          entityType: "diagnostic_result",
          entityId: amended.id,
          after: {
            orderId: order.id,
            orderItemId: item.id,
            supersedesId: current.id,
            resultVersion: amended.resultVersion,
            reason: input.reason,
          },
        },
        meta,
      );
      return {
        result: this.publicResult(amended),
        order: await this.publicOrder(tx, principal, order, true),
      };
    });
  }

  async listResultVersions(
    principal: Principal,
    itemId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const { item, order } = await this.loadItem(tx, principal, itemId, ORDER_READ_PERMISSIONS);
      const results = await tx.listDiagnosticResults(principal.organizationId, item.id);
      if (results.length > 0) {
        await auditClinical(
          tx,
          principal,
          {
            facilityId: order.facilityId,
            action: "diagnostic_result.read",
            entityType: "diagnostic_order_item",
            entityId: item.id,
            after: { orderId: order.id, versions: results.length },
          },
          meta,
        );
      }
      return { items: results.map((result) => this.publicResult(result)) };
    });
  }
}
