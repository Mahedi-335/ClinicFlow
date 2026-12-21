import { randomUUID } from "node:crypto";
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
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import {
  departmentInputSchema,
  departmentUpdateSchema,
  facilityInputSchema,
  facilityUpdateSchema,
  facilityWizardSchema,
  roomInputSchema,
  roomUpdateSchema,
} from "@clinicflow/shared";
import type { Principal } from "../auth/auth.service";
import { AuthGuard, CurrentPrincipal, RequirePermission } from "../auth/auth.guard";
import { AUTH_STORE, type AuthStore } from "../auth/store";
import { parseBody } from "../auth/validate";

/**
 * Facility setup + departments/rooms management.
 * Reads need an active membership; writes need facility.manage
 * (facility-scoped grants only work for their own facility).
 * Every write is audited inside the same tenant transaction.
 */
@ApiTags("facilities")
@ApiBearerAuth()
@UseGuards(AuthGuard)
@Controller()
export class FacilitiesController {
  constructor(@Inject(AUTH_STORE) private readonly store: AuthStore) {}

  @Post("facilities/wizard")
  @RequirePermission("facility.manage")
  async wizard(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(facilityWizardSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        name: input.facility.name,
        code: input.facility.code,
        type: input.facility.type,
        addressLine: input.facility.addressLine ?? null,
        city: input.facility.city ?? null,
        countryCode: input.facility.countryCode,
        phone: input.facility.phone ?? null,
        timezone: input.facility.timezone,
        status: "active",
      };
      await tx.createFacility(facility);
      const departments = [];
      for (const departmentInput of input.departments) {
        const department = {
          id: randomUUID(),
          organizationId: principal.organizationId,
          facilityId: facility.id,
          name: departmentInput.name,
          code: departmentInput.code,
        };
        await tx.createDepartment(department);
        const rooms = [];
        for (const roomInput of departmentInput.rooms) {
          const room = {
            id: randomUUID(),
            organizationId: principal.organizationId,
            facilityId: facility.id,
            departmentId: department.id,
            name: roomInput.name,
            code: roomInput.code,
          };
          await tx.createRoom(room);
          rooms.push(room);
        }
        departments.push({ ...department, rooms });
      }
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: facility.id,
        actorUserId: principal.userId,
        action: "facility.setup_wizard_completed",
        entityType: "facility",
        entityId: facility.id,
        after: {
          code: facility.code,
          departments: departments.length,
          rooms: departments.reduce((sum, d) => sum + d.rooms.length, 0),
        },
        ipAddress: ip,
        userAgent: userAgent ?? null,
      });
      return { facility, departments };
    });
  }

  @Get("facilities")
  listFacilities(@CurrentPrincipal() principal: Principal): Promise<unknown> {
    return this.store.withTenant(principal.organizationId, (tx) =>
      tx.listFacilities(principal.organizationId),
    );
  }

  @Post("facilities")
  @RequirePermission("facility.manage")
  async createFacility(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(facilityInputSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        name: input.name,
        code: input.code,
        type: input.type,
        addressLine: input.addressLine ?? null,
        city: input.city ?? null,
        countryCode: input.countryCode,
        phone: input.phone ?? null,
        timezone: input.timezone,
        status: "active",
      };
      await tx.createFacility(facility);
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: facility.id,
        actorUserId: principal.userId,
        action: "facility.created",
        entityType: "facility",
        entityId: facility.id,
        ipAddress: ip,
        userAgent: userAgent ?? null,
      });
      return facility;
    });
  }

  @Patch("facilities/:id")
  @RequirePermission("facility.manage", "params.id")
  async updateFacility(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(facilityUpdateSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = await tx.updateFacility(principal.organizationId, id, input);
      if (!facility) throw new HttpException("facility not found", 404);
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: id,
        actorUserId: principal.userId,
        action: "facility.updated",
        entityType: "facility",
        entityId: id,
        after: { ...input },
        ipAddress: ip,
        userAgent: userAgent ?? null,
      });
      return facility;
    });
  }

  @Get("departments")
  listDepartments(
    @CurrentPrincipal() principal: Principal,
    @Query("facilityId") facilityId?: string,
  ): Promise<unknown> {
    return this.store.withTenant(principal.organizationId, (tx) =>
      tx.listDepartments(principal.organizationId, facilityId),
    );
  }

  @Post("departments")
  @RequirePermission("facility.manage", "body.facilityId")
  async createDepartment(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(departmentInputSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = await tx.findFacility(principal.organizationId, input.facilityId);
      if (!facility) throw new HttpException("facility not found", 400);
      const department = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        name: input.name,
        code: input.code,
      };
      await tx.createDepartment(department);
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        actorUserId: principal.userId,
        action: "department.created",
        entityType: "department",
        entityId: department.id,
        ipAddress: ip,
        userAgent: userAgent ?? null,
      });
      return department;
    });
  }

  @Patch("departments/:id")
  @RequirePermission("facility.manage")
  async updateDepartment(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
  ): Promise<unknown> {
    const input = parseBody(departmentUpdateSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const department = await tx.updateDepartment(principal.organizationId, id, input);
      if (!department) throw new HttpException("department not found", 404);
      return department;
    });
  }

  @Delete("departments/:id")
  @HttpCode(200)
  @RequirePermission("facility.manage")
  async deleteDepartment(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
  ): Promise<{ ok: true }> {
    const deleted = await this.store.withTenant(principal.organizationId, (tx) =>
      tx.deleteDepartment(principal.organizationId, id),
    );
    if (!deleted) throw new HttpException("department not found", 404);
    return { ok: true };
  }

  @Get("rooms")
  listRooms(
    @CurrentPrincipal() principal: Principal,
    @Query("facilityId") facilityId?: string,
  ): Promise<unknown> {
    return this.store.withTenant(principal.organizationId, (tx) =>
      tx.listRooms(principal.organizationId, facilityId),
    );
  }

  @Post("rooms")
  @RequirePermission("facility.manage", "body.facilityId")
  async createRoom(
    @CurrentPrincipal() principal: Principal,
    @Body() body: unknown,
    @Ip() ip: string,
    @Headers("user-agent") userAgent?: string,
  ): Promise<unknown> {
    const input = parseBody(roomInputSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = await tx.findFacility(principal.organizationId, input.facilityId);
      if (!facility) throw new HttpException("facility not found", 400);
      const room = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        departmentId: input.departmentId ?? null,
        name: input.name,
        code: input.code,
      };
      await tx.createRoom(room);
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        actorUserId: principal.userId,
        action: "room.created",
        entityType: "room",
        entityId: room.id,
        ipAddress: ip,
        userAgent: userAgent ?? null,
      });
      return room;
    });
  }

  @Patch("rooms/:id")
  @RequirePermission("facility.manage")
  async updateRoom(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
    @Body() body: unknown,
  ): Promise<unknown> {
    const input = parseBody(roomUpdateSchema, body);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const room = await tx.updateRoom(principal.organizationId, id, input);
      if (!room) throw new HttpException("room not found", 404);
      return room;
    });
  }

  @Delete("rooms/:id")
  @HttpCode(200)
  @RequirePermission("facility.manage")
  async deleteRoom(
    @CurrentPrincipal() principal: Principal,
    @Param("id") id: string,
  ): Promise<{ ok: true }> {
    const deleted = await this.store.withTenant(principal.organizationId, (tx) =>
      tx.deleteRoom(principal.organizationId, id),
    );
    if (!deleted) throw new HttpException("room not found", 404);
    return { ok: true };
  }
}
