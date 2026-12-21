# Patients, practitioners and scheduling setup (Phase 4)

All routes are under `/api/v1`, need a bearer access token, and are
organization-scoped from the caller's membership — clients never
supply an organization id. The permission guard is deny-by-default;
facility-scoped role assignments only grant permission for that
facility where the route carries a facility id.

## Patients

| Route | Permission | Notes |
| --- | --- | --- |
| `POST /patients` | `patients.create` | Register; returns sequential org patient number `P-000001` |
| `GET /patients?query=&page=&pageSize=` | `patients.read` | Search name fragment, phone digits, exact patient number, exact identifier |
| `GET /patients/:id` | `patients.read` | Profile; clinical block only with `encounters.read` |
| `PATCH /patients/:id` | `patients.update` | Optimistic `version` required; stale version → 409 |
| `POST/DELETE /patients/:id/contacts[/:contactId]` | `patients.update` | Phone/email/address contacts |
| `POST/DELETE /patients/:id/identifiers[/:identifierId]` | `patients.update` | NID/passport/etc, unique per org+type |
| `GET /patients/:id/clinical` | `encounters.read` | Allergies, conditions, medical history |
| `POST /patients/:id/allergies` | `encounters.create` | Substance, reaction, severity |
| `POST /patients/:id/conditions` | `encounters.create` | Name, ICD-10 code, status, onset |
| `POST /patients/:id/medical-history` | `encounters.create` | Category, title, date, notes |
| `POST /patients/:id/documents` | `patients.read` + service check | Base64 upload, PDF/PNG/JPEG/WebP, max 10 MB |
| `GET /patients/:id/documents` | `patients.read` + service check | Metadata only, storage key never exposed |
| `GET /patients/:id/documents/:documentId/download-url` | `patients.read` + service check | Signed URL, 5-minute expiry |
| `GET /patient-documents/download/:token` | signed token | Memory-storage download endpoint only |

- **Patient numbers** are allocated from a per-organization sequence
  table inside the registration transaction, so they are sequential
  and unique per organization (`P-000001`, `P-000002`, …). Different
  organizations each start at `P-000001`.
- **Duplicate warning:** registration first looks for existing
  patients with the same phone (patient or contact phone), same
  name + date of birth, or same identifier. If any are found the API
  returns `409` with `code: "duplicate_patient_warning"` and the
  candidate basics plus match reasons. Nothing is auto-merged or
  created. Re-send with `confirmDuplicate: true` to register anyway.
- **Search indexes** (migration `0004`): trigram index on
  `lower(full_name)`, btree on patient number, date of birth,
  identifier value and contact value. Phone search matches on digits.
- **Restricted fields:** receptionist and billing roles see
  registration/contact basics and emergency contact only. Blood
  group, allergies, conditions and medical history require
  `encounters.read`; without it the profile returns `clinical: null`
  and the clinical endpoint returns 403. Clinical reads are audited
  (`patient.clinical_profile_read`).

## Patient documents (private storage)

- Storage abstraction with two implementations: S3-compatible
  (MinIO locally, S3 in production) and in-memory for dev/tests.
  Configured by `DOCUMENT_STORAGE=memory|s3` and `S3_ENDPOINT`,
  `S3_BUCKET`, `S3_ACCESS_KEY`, `S3_SECRET_KEY`, `S3_REGION`.
  Default: S3 when fully configured, memory outside production,
  fail-closed (503) in production without S3.
- Uploads validate MIME type (PDF/PNG/JPEG/WebP) and size (10 MB)
  and store SHA-256 checksum + metadata in `documents`. Bytes are
  uploaded only after patient/facility validation, and cleaned up if
  metadata creation fails.
- Downloads are never public URLs. The API issues a signed,
  short-lived (5 minute) URL — an S3 presigned GET, or an
  HMAC-signed token for memory storage (`DOCUMENT_SIGNING_SECRET`,
  falling back to `AUTH_JWT_SECRET`; production fails closed without
  a strong secret). Every issued URL writes a
  `document_access_logs` row and an audit event.
- Upload requires `patients.update` or `encounters.create`; list and
  download require `encounters.read` or `patients.update` (enforced
  in the service on top of the route guard).

## Practitioners and scheduling setup

| Route | Permission | Notes |
| --- | --- | --- |
| `POST /practitioners` | `facility.manage` | Profile: specialty, registration no, fee in minor units |
| `GET /practitioners`, `GET /practitioners/:id` | `patients.read` | Search/list + profile with credentials, assignments, availability, exceptions, capacity rules |
| `PATCH /practitioners/:id` | `facility.manage` | Optimistic `version` |
| `POST/DELETE /practitioners/:id/credentials[/:credentialId]` | `facility.manage` | License/registration credentials, verified flag |
| `POST /practitioners/:id/assignments` | `facility.manage` (facility-scoped) | Facility + optional department/room, tenant-checked |
| `PATCH/DELETE /practitioners/:id/assignments/:assignmentId` | `facility.manage` | |
| `POST /practitioners/:id/availability` | `facility.manage` (facility-scoped) | Weekly session: day, start/end, slot minutes, max patients |
| `PATCH/DELETE /practitioners/:id/availability/:availabilityId` | `facility.manage` | |
| `POST/DELETE /practitioners/:id/exceptions[/:exceptionId]` | `facility.manage` | Leave/holiday/exception/extra session, full or partial day |
| `PUT /practitioners/:id/capacity-rules` | `facility.manage` | Max per session/day, per facility or org-wide |
| `GET /practitioners/:id/availability-slots?facilityId=&from=&to=` | `appointments.manage` (facility-scoped) | Slots for Phase 5 |

- Assignment department/room must belong to the same facility and
  organization; cross-tenant references are rejected.
- **Availability slots** are facility-local wall times (the response
  carries the facility timezone). Weekly sessions generate slots of
  `slotMinutes`; leave/holiday/exception ranges remove overlapping
  slots (full-day when no times given); `extra_session` exceptions
  add a session. Capacity is the minimum of remaining slots, session
  `maxPatients`, and the capacity rule's `maxPerSession`;
  `capacityRemaining` also respects `maxPerDay` minus already-booked
  appointments that day (cancelled/no-show excluded). Booked counts
  come from the appointments table, which Phase 5 will populate.
  Date range is capped at 62 days.

## Audit events

`patient.created`, `patient.updated`, `patient.contact_added/removed`,
`patient.identifier_added/removed`, `patient.allergy_added`,
`patient.condition_added`, `patient.medical_history_added`,
`patient.clinical_profile_read`, `patient.document_uploaded`,
`patient.document_download_url_issued`, `practitioner.created`,
`practitioner.updated`, `practitioner.credential_added/removed`,
`practitioner.assigned`, `practitioner.assignment_updated/removed`,
`practitioner.availability_added/updated/removed`,
`practitioner.exception_added/removed`,
`practitioner.capacity_rule_set`.

## Schema (migration 0004)

New tenant tables, all with RLS enabled+forced and composite
tenant foreign keys: `patient_number_sequences`, `patient_conditions`,
`patient_medical_history`, `practitioner_credentials`,
`practitioner_exceptions`, `practitioner_capacity_rules`.
`practitioner_facilities` gains `room_id`. Search indexes as above.

## Honest limits

- Document upload is base64 JSON (10 MB cap), not multipart/streaming;
  virus scanning is not implemented yet.
- S3 storage is implemented with SigV4 signing but has only been
  exercised against the memory implementation and PGlite; a live
  MinIO/S3 round-trip still needs Docker/production verification.
- Availability slot times are facility-local; Phase 5 converts to UTC
  instants when booking.
- No patient merge tool: duplicates are warned about, never merged.
