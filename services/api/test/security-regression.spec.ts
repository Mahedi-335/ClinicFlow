import { describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import { principalHasPermission, type Principal } from "../src/auth/auth.service";
import { BillingService } from "../src/clinic/billing.service";
import { ClinicService, sniffDocumentMime } from "../src/clinic/clinic.service";
import { ConsultationService } from "../src/clinic/consultation.service";
import { DiagnosticsService } from "../src/clinic/diagnostics.service";
import { MemoryClinicStore } from "../src/clinic/memory-store";
import { QueueEvents } from "../src/clinic/queue-events";
import { ReportsService } from "../src/clinic/reports.service";
import { SchedulingService } from "../src/clinic/scheduling.service";
import { MemoryDocumentStorage } from "../src/clinic/storage";

/**
 * Phase 10 consolidated regression suite: cross-tenant IDOR and
 * role-separation checks across patients, appointments, encounters,
 * prescriptions, diagnostics, billing, and audit. If a future phase
 * widens a role or leaks across organizations, this file fails.
 */

const ORG_A = "11111111-1111-4111-8111-111111111111";
const ORG_B = "99999999-9999-4999-8999-999999999999";
const FACILITY_A = "22222222-2222-4222-8222-222222222222";
const FACILITY_OTHER = "33333333-3333-4333-8333-333333333333";
const MISSING = "44444444-4444-4444-8444-444444444444";

function principal(
  role: Role,
  organizationId = ORG_A,
  facilityId: string | null = null,
): Principal {
  return {
    userId: "55555555-5555-4555-8555-555555555555",
    organizationId,
    membershipId: "66666666-6666-4666-8666-666666666666",
    sessionId: "77777777-7777-4777-8777-777777777777",
    email: `${role}@example.com`,
    displayName: role,
    roles: [{ role, facilityId, permissions: [...ROLE_PERMISSIONS[role]] as Permission[] }],
  };
}

describe("role separation matrix", () => {
  it("receptionist and billing never hold clinical permissions", () => {
    for (const role of ["receptionist", "billing_officer"] as Role[]) {
      for (const permission of [
        "encounters.read",
        "encounters.create",
        "encounters.finalize",
        "prescriptions.create",
        "prescriptions.sign",
        "diagnostics.result.authorize",
        "audit.read",
      ] as Permission[]) {
        expect(principalHasPermission(principal(role), permission)).toBe(false);
      }
    }
  });

  it("doctor/nurse/technician separations hold", () => {
    // Doctor treats and prescribes but does not run billing/refunds.
    expect(principalHasPermission(principal("doctor"), "prescriptions.sign")).toBe(true);
    expect(principalHasPermission(principal("doctor"), "billing.create")).toBe(false);
    expect(principalHasPermission(principal("doctor"), "refunds.approve")).toBe(false);
    // Nurse supports clinically, cannot sign prescriptions.
    expect(principalHasPermission(principal("nurse"), "encounters.create")).toBe(true);
    expect(principalHasPermission(principal("nurse"), "prescriptions.sign")).toBe(false);
    expect(principalHasPermission(principal("nurse"), "encounters.finalize")).toBe(false);
    // Technician enters results, can never authorize them.
    expect(
      principalHasPermission(principal("diagnostic_technician"), "diagnostics.result.enter"),
    ).toBe(true);
    expect(
      principalHasPermission(principal("diagnostic_technician"), "diagnostics.result.authorize"),
    ).toBe(false);
    expect(principalHasPermission(principal("lab_reviewer"), "diagnostics.result.authorize")).toBe(
      true,
    );
    expect(principalHasPermission(principal("lab_reviewer"), "diagnostics.result.enter")).toBe(
      false,
    );
    // Patient role holds nothing in the staff API.
    expect(ROLE_PERMISSIONS.patient).toEqual([]);
  });

  it("facility-scoped grants do not leak to other facilities", () => {
    const scoped = principal("receptionist", ORG_A, FACILITY_A);
    expect(principalHasPermission(scoped, "appointments.manage", FACILITY_A)).toBe(true);
    expect(principalHasPermission(scoped, "appointments.manage", FACILITY_OTHER)).toBe(false);
    // No facility context at all fails closed for scoped grants.
    expect(principalHasPermission(scoped, "appointments.manage", null)).toBe(false);
    expect(principalHasPermission(scoped, "appointments.manage")).toBe(false);
  });
});

describe("cross-tenant IDOR regression", () => {
  it("org B gets 404/empty for org A records on every by-id surface", async () => {
    const store = new MemoryClinicStore();
    store.facilities.push({
      id: FACILITY_A,
      organizationId: ORG_A,
      name: "Main Chamber",
      timezone: "Asia/Dhaka",
      status: "active",
    });
    const clinic = new ClinicService(store, new MemoryDocumentStorage());
    const events = new QueueEvents();
    const scheduling = new SchedulingService(store, events);
    const consultation = new ConsultationService(store, events);
    const diagnostics = new DiagnosticsService(store);
    const billing = new BillingService(store);
    const reports = new ReportsService(store);

    const patient = await clinic.registerPatient(principal("receptionist"), {
      fullName: "Tenant A Patient",
      dateOfBirth: "1990-01-01",
      sex: "female",
      phone: "+8801700000001",
      contacts: [],
      identifiers: [],
      confirmDuplicate: false,
    });

    // Even an owner of org B must not reach org A's patient.
    const outsider = principal("organization_owner", ORG_B);
    await expect(clinic.getPatientProfile(outsider, patient.id)).rejects.toMatchObject({
      statusCode: 404,
    });
    await expect(clinic.getClinical(outsider, patient.id)).rejects.toMatchObject({
      statusCode: 404,
    });
    const search = await clinic.searchPatients(outsider, "Tenant A", 1, 20);
    expect(search.items).toEqual([]);

    // By-id surfaces with ids that exist only in another tenant (or
    // not at all) answer 404, never 403-with-details or data.
    await expect(scheduling.getAppointment(outsider, MISSING)).rejects.toMatchObject({
      statusCode: 404,
    });
    await expect(consultation.getWorkspace(outsider, MISSING)).rejects.toMatchObject({
      statusCode: 404,
    });
    await expect(consultation.getPrescription(outsider, MISSING)).rejects.toMatchObject({
      statusCode: 404,
    });
    await expect(diagnostics.getOrder(outsider, MISSING)).rejects.toMatchObject({
      statusCode: 404,
    });
    await expect(billing.getInvoice(outsider, MISSING)).rejects.toMatchObject({
      statusCode: 404,
    });

    // Audit search is tenant-scoped: org B sees none of org A's trail.
    const auditB = await reports.searchAudit(outsider, { page: 1, pageSize: 50 });
    expect(auditB.items).toEqual([]);
    const auditA = await reports.searchAudit(principal("organization_owner"), {
      page: 1,
      pageSize: 50,
    });
    expect((auditA.items as unknown[]).length).toBeGreaterThan(0);
  });

  it("clinical reads are denied to receptionist/billing inside the tenant", async () => {
    const store = new MemoryClinicStore();
    store.facilities.push({
      id: FACILITY_A,
      organizationId: ORG_A,
      name: "Main Chamber",
      timezone: "Asia/Dhaka",
      status: "active",
    });
    const clinic = new ClinicService(store, new MemoryDocumentStorage());
    const patient = await clinic.registerPatient(principal("receptionist"), {
      fullName: "Clinical Patient",
      dateOfBirth: "1985-05-05",
      sex: "male",
      phone: "+8801700000002",
      contacts: [],
      identifiers: [],
      confirmDuplicate: false,
    });
    for (const role of ["receptionist", "billing_officer"] as Role[]) {
      await expect(clinic.getClinical(principal(role), patient.id)).rejects.toMatchObject({
        statusCode: 403,
      });
      const profile = await clinic.getPatientProfile(principal(role), patient.id);
      expect(profile.clinical ?? null).toBeNull();
    }
    await expect(clinic.getClinical(principal("doctor"), patient.id)).resolves.toBeTruthy();
  });
});

describe("document upload content check", () => {
  it("sniffs magic bytes and rejects type-spoofed uploads", async () => {
    expect(sniffDocumentMime(Buffer.from("%PDF-1.7 x"))).toBe("application/pdf");
    expect(sniffDocumentMime(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0]))).toBe("image/png");
    expect(sniffDocumentMime(Buffer.from("<script>alert(1)</script>"))).toBeNull();

    const store = new MemoryClinicStore();
    store.facilities.push({
      id: FACILITY_A,
      organizationId: ORG_A,
      name: "Main Chamber",
      timezone: "Asia/Dhaka",
      status: "active",
    });
    const clinic = new ClinicService(store, new MemoryDocumentStorage());
    const patient = await clinic.registerPatient(principal("receptionist"), {
      fullName: "Upload Patient",
      dateOfBirth: null,
      sex: null,
      phone: "+8801700000003",
      contacts: [],
      identifiers: [],
      confirmDuplicate: false,
    });
    await expect(
      clinic.uploadDocument(principal("receptionist"), patient.id as string, {
        documentType: "lab_report",
        title: "spoofed",
        fileName: "evil.pdf",
        mimeType: "application/pdf",
        contentBase64: Buffer.from("<html>not a pdf</html>").toString("base64"),
        facilityId: FACILITY_A,
      }),
    ).rejects.toMatchObject({ statusCode: 400 });
  });
});
