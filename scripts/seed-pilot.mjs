#!/usr/bin/env node
/**
 * ClinicFlow pilot/demo seed (Phase 10). Creates a clearly-labelled
 * DEMO clinic through the public API: organization + owner, facility
 * with department/room, staff invitations, practitioners with
 * availability, billing + diagnostic catalogs, sample patients, and
 * today's appointments. NO real patient data — every name is demo.
 *
 * Idempotent-ish: if the slug exists it logs in as the owner and
 * skips items that already exist (matched by code/phone/name), so
 * re-running does not duplicate the clinic.
 *
 * Env:
 *   API_BASE               default http://127.0.0.1:3000/api/v1
 *   PILOT_SLUG             default demo-clinic
 *   PILOT_OWNER_EMAIL      default owner@demo.example.com
 *   PILOT_OWNER_PASSWORD   required, min 10 chars, never printed
 * Staff invitations are created for demo addresses; invite tokens go
 * through the email provider (dev console log locally) and are
 * never printed by this script. Set real staff emails via
 * PILOT_DOCTOR_EMAIL / PILOT_RECEPTION_EMAIL for a real pilot.
 */
const base = process.env.API_BASE ?? "http://127.0.0.1:3000/api/v1";
const slug = process.env.PILOT_SLUG ?? "demo-clinic";
const ownerEmail = process.env.PILOT_OWNER_EMAIL ?? "owner@demo.example.com";
const ownerPassword = process.env.PILOT_OWNER_PASSWORD;
if (!ownerPassword || ownerPassword.length < 10) {
  console.error("PILOT_OWNER_PASSWORD is required (min 10 characters)");
  process.exit(1);
}

async function req(method, path, { token, body } = {}) {
  const res = await fetch(`${base}${path}`, {
    method,
    headers: {
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const parsed = await res.json().catch(() => null);
  return { status: res.status, body: parsed };
}

function items(body) {
  if (Array.isArray(body)) return body;
  return body?.items ?? [];
}

let token;
const register = await req("POST", "/auth/register-organization", {
  body: {
    organizationName: "Demo Clinic (pilot seed)",
    organizationSlug: slug,
    timezone: "Asia/Dhaka",
    defaultCurrency: "BDT",
    defaultLocale: "en",
    ownerDisplayName: "Demo Owner",
    ownerEmail,
    ownerPassword,
    facility: {
      name: "Demo Main Chamber",
      code: "MAIN",
      type: "multi_doctor_clinic",
      city: "Dhaka",
    },
  },
});
if (register.status === 201) {
  token = register.body.accessToken;
  console.log(`created demo organization '${slug}'`);
} else {
  const login = await req("POST", "/auth/login", {
    body: { organizationSlug: slug, email: ownerEmail, password: ownerPassword },
  });
  if (login.status !== 200 || !login.body?.accessToken) {
    console.error(
      `register failed (${register.status}) and owner login failed (${login.status}); ` +
        "check API_BASE and PILOT_OWNER_PASSWORD",
    );
    process.exit(1);
  }
  token = login.body.accessToken;
  console.log(`demo organization '${slug}' already exists; continuing idempotently`);
}

const facilities = items((await req("GET", "/facilities", { token })).body);
const facility = facilities[0];
if (!facility) throw new Error("no facility found after registration");
console.log(`facility: ${facility.name} (${facility.code ?? facility.id})`);

// Department + room (skip when present).
const departments = items(
  (await req("GET", `/departments?facilityId=${facility.id}`, { token })).body,
);
let department = departments.find((d) => d.name === "General Medicine");
if (!department) {
  const created = await req("POST", "/departments", {
    token,
    body: { facilityId: facility.id, name: "General Medicine", code: "GM" },
  });
  department = created.body;
  console.log("created department General Medicine");
}
const rooms = items((await req("GET", `/rooms?facilityId=${facility.id}`, { token })).body);
let room = rooms.find((r) => r.name === "Room 1");
if (!room) {
  const created = await req("POST", "/rooms", {
    token,
    body: { facilityId: facility.id, departmentId: department.id, name: "Room 1", code: "R1" },
  });
  room = created.body;
  console.log("created Room 1");
}

// Staff invitations (tokens delivered by email provider, not printed).
for (const staff of [
  { email: process.env.PILOT_DOCTOR_EMAIL ?? "doctor@demo.example.com", displayName: "Demo Doctor", role: "doctor" },
  { email: process.env.PILOT_RECEPTION_EMAIL ?? "reception@demo.example.com", displayName: "Demo Receptionist", role: "receptionist" },
  { email: process.env.PILOT_NURSE_EMAIL ?? "nurse@demo.example.com", displayName: "Demo Nurse", role: "nurse" },
]) {
  const invite = await req("POST", "/users/invite", {
    token,
    body: { ...staff, facilityId: facility.id },
  });
  console.log(
    invite.status === 201
      ? `invited ${staff.role} ${staff.email} (token sent via email provider)`
      : `invite ${staff.email}: HTTP ${invite.status} (may already exist)`,
  );
}

// Practitioner + assignment + availability + capacity.
const practitioners = items((await req("GET", "/practitioners", { token })).body);
let practitioner = practitioners.find((p) => p.fullName === "Dr. Demo Rahman");
if (!practitioner) {
  const created = await req("POST", "/practitioners", {
    token,
    body: {
      fullName: "Dr. Demo Rahman",
      title: "Dr.",
      specialty: "General Medicine",
      registrationNumber: "DEMO-REG-001",
      consultationFeeMinor: 50_000,
      consultationFeeCurrency: "BDT",
    },
  });
  practitioner = created.body;
  await req("POST", `/practitioners/${practitioner.id}/assignments`, {
    token,
    body: { facilityId: facility.id, departmentId: department.id, roomId: room.id, isPrimary: true },
  });
  for (let dayOfWeek = 0; dayOfWeek <= 6; dayOfWeek += 1) {
    await req("POST", `/practitioners/${practitioner.id}/availability`, {
      token,
      body: {
        facilityId: facility.id,
        dayOfWeek,
        startsAt: "09:00",
        endsAt: "21:00",
        slotMinutes: 15,
        maxPatients: 60,
      },
    });
  }
  await req("PUT", `/practitioners/${practitioner.id}/capacity-rules`, {
    token,
    body: { facilityId: facility.id, maxPerSession: 60, maxPerDay: 80 },
  });
  console.log("created practitioner Dr. Demo Rahman with daily 09:00-21:00 availability");
}

// Catalogs.
const services = items((await req("GET", "/billing/services", { token })).body);
if (!services.some((s) => s.code === "CONSULT")) {
  await req("POST", "/billing/services", {
    token,
    body: {
      facilityId: facility.id,
      code: "CONSULT",
      name: "General Consultation",
      category: "consultation",
      priceMinor: 50_000,
      currency: "BDT",
      taxRateBps: 0,
    },
  });
  console.log("created billing service CONSULT (500 BDT)");
}
const catalog = items((await req("GET", "/diagnostics/catalog", { token })).body);
if (!catalog.some((c) => c.code === "CBC")) {
  await req("POST", "/diagnostics/catalog", {
    token,
    body: {
      code: "CBC",
      name: "Complete Blood Count",
      category: "hematology",
      specimenType: "blood",
      priceMinor: 80_000,
      currency: "BDT",
      referenceRange: "WBC 4.0-11.0 x10^9/L",
      turnaroundHours: 6,
    },
  });
  console.log("created diagnostic catalog CBC (800 BDT)");
}

// Sample patients (demo only) + one appointment today if a slot fits.
const demoPatients = [
  { fullName: "Demo Patient One", dateOfBirth: "1990-05-17", sex: "female", phone: "+8801700000101", city: "Dhaka" },
  { fullName: "Demo Patient Two", dateOfBirth: "1984-11-02", sex: "male", phone: "+8801700000102", city: "Dhaka" },
  { fullName: "Demo Patient Three", dateOfBirth: "2001-02-20", sex: "female", phone: "+8801700000103", city: "Dhaka" },
];
const patientIds = [];
for (const demo of demoPatients) {
  const found = items(
    (await req("GET", `/patients?query=${encodeURIComponent(demo.phone)}&page=1&pageSize=5`, { token })).body,
  );
  if (found.length > 0) {
    patientIds.push(found[0].id);
    continue;
  }
  const created = await req("POST", "/patients", { token, body: demo });
  if (created.status === 201) {
    patientIds.push(created.body.id);
    console.log(`created ${demo.fullName} (${created.body.patientNumber})`);
  }
}

const today = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Dhaka" }).format(new Date());
const slots = await req(
  "GET",
  `/appointments/slots?practitionerId=${practitioner.id}&facilityId=${facility.id}&from=${today}&to=${today}`,
  { token },
);
const allSlots = (slots.body?.days ?? []).flatMap((d) =>
  (d.sessions ?? []).flatMap((session) => session.slots ?? []),
);
const slot = allSlots.find(
  (s) => s.available && Date.parse(s.startsAt) > Date.now() + 60_000,
);
if (slot && patientIds[0]) {
  const booked = await req("POST", "/appointments", {
    token,
    body: {
      patientId: patientIds[0],
      practitionerId: practitioner.id,
      facilityId: facility.id,
      departmentId: department.id,
      roomId: room.id,
      startsAt: slot.startsAt,
      endsAt: slot.endsAt,
      source: "booked",
      reasonCategory: "consultation",
    },
  });
  console.log(
    booked.status === 201
      ? `booked demo appointment today at ${slot.startsAt}`
      : `demo appointment skipped (HTTP ${booked.status}; slot may be taken/past)`,
  );
}

console.log(
  `pilot seed done for '${slug}'. Owner login: ${ownerEmail} (password from PILOT_OWNER_PASSWORD, not printed).`,
);
console.log("DEMO DATA ONLY - delete or rename before any real patient use.");
