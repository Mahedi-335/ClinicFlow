import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Inject,
  Injectable,
  SetMetadata,
  UnauthorizedException,
  createParamDecorator,
} from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import type { Permission } from "@clinicflow/shared";
import {
  AuthService,
  principalHasPermission,
  resolvePermissionScope,
  type Principal,
} from "./auth.service";
import { verifyAccessToken } from "./crypto";

export const REQUIRE_PERMISSION = "clinicflow:require-permission";
export const FACILITY_FROM = "clinicflow:facility-from";

export interface PermissionRequirement {
  permission: Permission;
  /** Where to read the facility id for facility-scoped grants:
   *  "params.facilityId" | "params.id" | "body.facilityId" | "query.facilityId".
   *  Omit for org-wide-only routes. */
  facilityFrom?: string;
  /** Org-level routes only (patient registry, practitioner list):
   *  the facility id may be omitted, in which case an org-wide
   *  grant or an unambiguous single-facility scoped grant applies
   *  (see resolvePermissionScope). A supplied facility id must
   *  still match a grant. Never set this on facility-partitioned
   *  routes (appointments, queue, billing, encounters, reports). */
  facilityOptional?: boolean;
}

/**
 * Mark a protected route with the permission it needs. Routes under
 * AuthGuard without this decorator still require a valid session
 * (authenticated member), but no specific permission.
 */
export const RequirePermission = (
  permission: Permission,
  facilityFrom?: string,
  options?: { facilityOptional?: boolean },
): MethodDecorator & ClassDecorator =>
  SetMetadata(REQUIRE_PERMISSION, {
    permission,
    facilityFrom,
    facilityOptional: options?.facilityOptional,
  } satisfies PermissionRequirement);

export const CurrentPrincipal = createParamDecorator(
  (_data: unknown, ctx: ExecutionContext): Principal => {
    const request = ctx.switchToHttp().getRequest<{ principal: Principal }>();
    return request.principal;
  },
);

interface RequestLike {
  headers: Record<string, string | string[] | undefined>;
  params?: Record<string, string>;
  query?: Record<string, unknown>;
  body?: Record<string, unknown>;
  principal?: Principal;
  /** Facility the request was authorized for, when resolved. */
  facilityId?: string | null;
  ip?: string;
}

function readFacilityId(request: RequestLike, facilityFrom?: string): string | null {
  if (!facilityFrom) return null;
  const [source, key] = facilityFrom.split(".");
  const bag =
    source === "params" ? request.params : source === "query" ? request.query : request.body;
  const value = bag?.[key];
  return typeof value === "string" && value.length > 0 ? value : null;
}

/**
 * Deny-by-default guard for every protected route:
 * 1. Bearer access token must verify and be unexpired.
 * 2. Session + membership are re-checked in the store, so logout,
 *    suspension, revocation and role changes apply immediately.
 * 3. @RequirePermission routes additionally need the permission,
 *    honouring facility-scoped role assignments.
 */
@Injectable()
export class AuthGuard implements CanActivate {
  constructor(
    @Inject(AuthService) private readonly auth: AuthService,
    @Inject(Reflector) private readonly reflector: Reflector,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const request = context.switchToHttp().getRequest<RequestLike>();
    const header = request.headers["authorization"];
    const token =
      typeof header === "string" && header.startsWith("Bearer ")
        ? header.slice("Bearer ".length)
        : null;
    if (!token) throw new UnauthorizedException("missing bearer token");
    const claims = verifyAccessToken(token);
    if (!claims) throw new UnauthorizedException("invalid or expired access token");
    const principal = await this.auth.resolvePrincipal(claims);
    if (!principal) throw new UnauthorizedException("session is no longer valid");
    request.principal = principal;

    const requirement = this.reflector.getAllAndOverride<PermissionRequirement | undefined>(
      REQUIRE_PERMISSION,
      [context.getHandler(), context.getClass()],
    );
    if (requirement) {
      const facilityId = readFacilityId(request, requirement.facilityFrom);
      if (requirement.facilityFrom && requirement.facilityOptional) {
        const scope = resolvePermissionScope(principal, requirement.permission, facilityId);
        if (!scope.allowed) {
          throw new ForbiddenException(
            scope.reason === "facility-context-required"
              ? "facility context is required"
              : `missing permission: ${requirement.permission}`,
          );
        }
        request.facilityId = scope.facilityId;
      } else {
        if (requirement.facilityFrom && !facilityId) {
          throw new ForbiddenException("facility context is required");
        }
        if (!principalHasPermission(principal, requirement.permission, facilityId)) {
          throw new ForbiddenException(`missing permission: ${requirement.permission}`);
        }
        request.facilityId = facilityId;
      }
    }
    return true;
  }
}
