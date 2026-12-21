import { z } from "zod";
import type { Permission, Role } from "./permissions";

/** Tenant context is always derived from authenticated membership on
 *  the server, never trusted from a client-supplied organization id. */
export interface TenantContext {
  organizationId: string;
  facilityId: string | null;
  userId: string;
  role: Role;
  permissions: readonly Permission[];
}

export const healthResponseSchema = z.object({
  status: z.literal("ok"),
  service: z.string(),
  version: z.string(),
  timestamp: z.string().datetime(),
  uptimeSeconds: z.number().nonnegative(),
});
export type HealthResponse = z.infer<typeof healthResponseSchema>;

export const paginationQuerySchema = z.object({
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(100).default(20),
});
export type PaginationQuery = z.infer<typeof paginationQuerySchema>;

export interface Paginated<T> {
  items: T[];
  page: number;
  pageSize: number;
  total: number;
}

export interface ApiErrorBody {
  statusCode: number;
  error: string;
  message: string;
  requestId?: string;
}

/** Money is always integer minor units (e.g. poisha/cents), never float. */
export interface Money {
  amountMinor: number;
  currency: string;
}
