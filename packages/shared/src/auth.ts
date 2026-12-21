import { z } from "zod";
import { PERMISSIONS, STAFF_ASSIGNABLE_ROLES } from "./permissions";

/** Clinic modules an organization can enable or disable (Phase 3). */
export const MODULES = [
  "appointments",
  "queue",
  "consultation",
  "prescriptions",
  "diagnostics",
  "billing",
  "notifications",
  "reports",
] as const;
export type ModuleCode = (typeof MODULES)[number];

export const FACILITY_TYPES = [
  "single_doctor_chamber",
  "multi_doctor_clinic",
  "general_practice",
  "specialty_clinic",
  "polyclinic",
  "diagnostic_center",
  "outpatient_center",
  "multi_branch_network",
] as const;
export type FacilityType = (typeof FACILITY_TYPES)[number];

const email = z.string().trim().toLowerCase().email().max(254);
const password = z.string().min(10, "password must be at least 10 characters").max(128);
const slug = z
  .string()
  .trim()
  .toLowerCase()
  .regex(/^[a-z0-9][a-z0-9-]{1,62}$/, "slug: lowercase letters, digits and hyphens");

export const registerOrganizationSchema = z.object({
  organizationName: z.string().trim().min(2).max(160),
  organizationSlug: slug,
  timezone: z.string().trim().min(1).max(64).default("Asia/Dhaka"),
  defaultCurrency: z.string().trim().length(3).toUpperCase().default("BDT"),
  defaultLocale: z.string().trim().min(2).max(16).default("en"),
  ownerDisplayName: z.string().trim().min(2).max(160),
  ownerEmail: email,
  ownerPassword: password,
  facility: z
    .object({
      name: z.string().trim().min(2).max(160),
      code: z.string().trim().min(1).max(32),
      type: z.enum(FACILITY_TYPES),
      city: z.string().trim().max(120).optional(),
      phone: z.string().trim().max(32).optional(),
    })
    .optional(),
});
export type RegisterOrganizationInput = z.infer<typeof registerOrganizationSchema>;

export const loginSchema = z.object({
  organizationSlug: slug,
  email,
  password: z.string().min(1).max(128),
});
export type LoginInput = z.infer<typeof loginSchema>;

export const refreshSchema = z.object({
  refreshToken: z.string().min(16).max(512),
});

export const passwordResetRequestSchema = z.object({ email });
export const passwordResetConfirmSchema = z.object({
  token: z.string().min(16).max(512),
  newPassword: password,
});

export const inviteUserSchema = z.object({
  email,
  displayName: z.string().trim().min(2).max(160),
  role: z.enum(STAFF_ASSIGNABLE_ROLES),
  facilityId: z.string().uuid().nullable().optional(),
});
export type InviteUserInput = z.infer<typeof inviteUserSchema>;

export const acceptInvitationSchema = z.object({
  token: z.string().min(16).max(512),
  password,
  displayName: z.string().trim().min(2).max(160).optional(),
});

export const mfaVerifySchema = z.object({
  challengeToken: z.string().min(16).max(512),
  code: z.string().trim().min(6).max(32),
});
export const mfaCodeSchema = z.object({ code: z.string().trim().min(6).max(32) });

export const roleAssignmentSchema = z.object({
  assignments: z
    .array(
      z.object({
        role: z.enum(STAFF_ASSIGNABLE_ROLES),
        facilityId: z.string().uuid().nullable().default(null),
      }),
    )
    .min(1)
    .max(20),
});
export type RoleAssignmentInput = z.infer<typeof roleAssignmentSchema>;

export const facilityInputSchema = z.object({
  name: z.string().trim().min(2).max(160),
  code: z.string().trim().min(1).max(32),
  type: z.enum(FACILITY_TYPES),
  addressLine: z.string().trim().max(240).optional(),
  city: z.string().trim().max(120).optional(),
  countryCode: z.string().trim().length(2).toUpperCase().default("BD"),
  phone: z.string().trim().max(32).optional(),
  timezone: z.string().trim().min(1).max(64).default("Asia/Dhaka"),
});
export type FacilityInput = z.infer<typeof facilityInputSchema>;
export const facilityUpdateSchema = facilityInputSchema.partial().extend({
  status: z.enum(["active", "inactive"]).optional(),
});

export const departmentInputSchema = z.object({
  facilityId: z.string().uuid(),
  name: z.string().trim().min(2).max(160),
  code: z.string().trim().min(1).max(32),
});
export const departmentUpdateSchema = departmentInputSchema.omit({ facilityId: true }).partial();

export const roomInputSchema = z.object({
  facilityId: z.string().uuid(),
  departmentId: z.string().uuid().nullable().optional(),
  name: z.string().trim().min(1).max(160),
  code: z.string().trim().min(1).max(32),
});
export const roomUpdateSchema = roomInputSchema.omit({ facilityId: true }).partial();

export const facilityWizardSchema = z.object({
  facility: facilityInputSchema,
  departments: z
    .array(
      z.object({
        name: z.string().trim().min(2).max(160),
        code: z.string().trim().min(1).max(32),
        rooms: z
          .array(
            z.object({
              name: z.string().trim().min(1).max(160),
              code: z.string().trim().min(1).max(32),
            }),
          )
          .max(50)
          .default([]),
      }),
    )
    .max(50)
    .default([]),
});
export type FacilityWizardInput = z.infer<typeof facilityWizardSchema>;

export const moduleToggleSchema = z.object({ enabled: z.boolean() });

export const organizationUpdateSchema = z.object({
  name: z.string().trim().min(2).max(160).optional(),
  timezone: z.string().trim().min(1).max(64).optional(),
  defaultCurrency: z.string().trim().length(3).toUpperCase().optional(),
  defaultLocale: z.string().trim().min(2).max(16).optional(),
});

export const permissionSchema = z.enum(PERMISSIONS);
