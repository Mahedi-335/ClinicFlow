# Consultation, prescription and diagnostics (Phase 6)

All endpoints are under `/api/v1`, need a bearer access token, and
check permissions in the backend against the entity's facility, so
facility-scoped role grants keep working. Tenant context always
comes from the authenticated membership, never from the client.

## Clinical-safety rules

- The system only records what authorized humans enter. There is no
  autonomous diagnosis, treatment recommendation, prescription
  approval, or unsupervised medication change anywhere.
- Signed clinical notes, signed prescriptions, and authorized
  diagnostic results are **never overwritten**. An amendment
  inserts a new signed/authorized version that supersedes the
  original; every version stays retrievable.
- Allergy matching only warns. If a prescription item's medicine or
  generic name matches a recorded patient allergy (simple normalized
  name match), create/update/sign/amend return
  `409 { code: "allergy_warning", warnings: [...] }` until the
  prescriber resubmits with `confirmAllergyWarning: true`. Nothing
  is auto-blocked and nothing is auto-prescribed.
- Result entry and result authorization are separate permissions
  held by separate people. The authorizer must not be the user who
  entered the result (`403 result_self_authorization`), including
  for organization owners. Technicians cannot authorize their own
  results.
- Sensitive reads are audited: encounter workspace, clinical note,
  prescription (including print data), and diagnostic results.

## Who can do what

| Permission | Roles (default map) | Used for |
| --- | --- | --- |
| `encounters.read` | doctor, nurse, medical director, owner | workspace, note/vitals read, prescription read |
| `encounters.create` | doctor, nurse, medical director, owner | start encounter, record vitals, draft note |
| `encounters.finalize` | doctor, medical director, owner | sign/amend note, complete/cancel encounter |
| `prescriptions.create` | doctor, medical director, owner | draft create/update/cancel |
| `prescriptions.sign` | doctor, medical director, owner | sign, amend |
| `diagnostics.order` | doctor, medical director, owner | catalog manage, order, cancel |
| `diagnostics.result.enter` | diagnostic technician, owner | collect, process, enter result |
| `diagnostics.result.authorize` | lab reviewer, medical director, owner | authorize, amend result |

Receptionist and billing officer have none of these permissions:
they get `403` on encounters, notes, prescriptions, orders, and
results. Billing may read the diagnostic catalog (prices) for
Phase 7 invoicing, never result values. The diagnostic
`clinicalIndication` is only returned to `encounters.read` /
`diagnostics.order` principals.

## Encounters and the doctor workspace

- `POST /encounters` with exactly one of `appointmentId`
  (must be `checked_in` or `in_progress`) or `queueEntryId`
  (must be `serving`). Starting moves the queue entry to `serving`
  (one serving patient per queue), moves the appointment to
  `in_progress`, writes status history, and publishes the live
  queue event. One active encounter per appointment, enforced in
  the service and by a partial unique index.
- `GET /encounters/:id` is the doctor workspace: patient basics,
  allergies, conditions, medical history, previous completed
  encounters, current note, and vitals sets. Audited.
- `GET /encounters?patientId=&practitionerId=&facilityId=&status=`
- `POST /encounters/:id/complete` (`encounters.finalize`) completes
  the encounter, the appointment, and the serving queue entry
  together, cancels scheduled reminders, and publishes the queue
  event. A still-draft note does not block completion; the response
  reports `noteStatus`.
- `POST /encounters/:id/cancel` with a reason. The queue entry goes
  back to `called`; the appointment stays `in_progress` so a new
  encounter can start for the same visit.

## Vitals

- `POST /encounters/:id/vitals` (`encounters.create`, so nurses can
  record) accepts any subset of systolic/diastolic BP, pulse,
  temperature (value + `C`/`F`), respiratory rate, SpO2, weight,
  height, and blood glucose. Impossible values are rejected by
  schema ranges (including systolic > diastolic and unit-aware
  temperature). BMI is computed server-side when weight and height
  are present. Each call is one observation set; multiple sets per
  encounter are kept with recorder and time.
- `GET /encounters/:id/vitals` returns sets grouped by recording.

## Clinical notes

Content fields: chief complaint, symptoms, history of present
illness, examination, assessment, care plan, follow-up advice and
follow-up date.

- `PATCH /encounters/:id/note` creates the draft on first save and
  autosaves after that. Sends carry the optimistic `version`;
  a stale version returns `409 version_conflict`. Partial content
  merges into the draft.
- `POST /encounters/:id/note/sign` (`encounters.finalize`) locks
  the note as `final` with signer and time. A signed note cannot be
  edited (`409 note_signed`).
- `POST /encounters/:id/note/amend` with a reason and content
  changes creates a new signed version (`noteVersion + 1`,
  `supersedesId` pointing at the original, which becomes
  `superseded`). Only the note author, medical director, or owner
  may amend.
- `GET /encounters/:id/note` (audited) and
  `GET /encounters/:id/note/versions` (full history).

## Prescriptions

- `POST /prescriptions` creates a draft for an encounter. Items
  carry medicine/generic name, strength, dosage form, dose, route,
  structured frequency code (e.g. `1+0+1`, `BD`, `SOS`) plus human
  frequency text, duration days, food timing, and instructions.
  Quantity is computed from a numeric frequency code or
  OD/HS/BD/TDS/QID times duration when not entered; SOS/PRN stays
  unknown unless entered.
- `PATCH /prescriptions/:id` edits a draft with optimistic version.
- `POST /prescriptions/:id/sign` (`prescriptions.sign`) allocates
  the sequential per-organization prescription number
  (`RX-000001`, atomic sequence table) and locks the prescription.
  Allergy warnings are re-checked at signing.
- `POST /prescriptions/:id/amend` with a reason creates a new
  signed version under the same prescription number; the original
  becomes `amended`. Only the prescriber, medical director, or
  owner may amend.
- `POST /prescriptions/:id/cancel` cancels a draft only.
- `GET /prescriptions/:id`, `GET /prescriptions?patientId=&encounterId=&status=`,
  `GET /prescriptions/:id/versions`.
- `GET /prescriptions/:id/print-data` returns the structured
  print/export payload for the app to render (clinic header,
  patient, practitioner with registration and credentials, items,
  advice, follow-up, signature block). Signed prescriptions only.
  No PDF is generated server-side.

## Diagnostics

- Catalog: `POST /diagnostics/catalog`, `GET /diagnostics/catalog?query=&status=`,
  `PATCH /diagnostics/catalog/:id` (code is immutable). Items carry
  code, name, category, specimen type, price in integer minor
  units (Phase 7 billing link), currency, reference range, and
  turnaround hours.
- `POST /diagnostics/orders` from an encounter, or standalone with
  `patientId` + `facilityId`. Priority is `routine` / `urgent` /
  `stat`. Item prices are snapshotted from the catalog at order
  time. Inactive catalog items cannot be ordered.
- Specimen flow per item: `POST /diagnostics/order-items/:id/collect`
  (specimen id/barcode, collector, time) ->
  `POST /diagnostics/order-items/:id/processing` ->
  `POST /diagnostics/order-items/:id/result`
  (`diagnostics.result.enter`; value, numeric value, unit,
  reference-range snapshot defaulting to the catalog range, flag
  `normal`/`high`/`low`/`critical`, interpretation). The order
  status is derived from its items:
  ordered -> collected -> processing -> completed -> reviewed.
- `POST /diagnostics/results/:id/authorize`
  (`diagnostics.result.authorize`, different user than the enterer)
  marks the item `reviewed`.
- `POST /diagnostics/results/:id/amend` with a reason creates a new
  authorized version; the original becomes `superseded`.
  `GET /diagnostics/order-items/:id/results` returns the history.
- A `critical` flag creates a pending in-app notification record
  for the ordering practitioner (deduplicated per result version).
  Sending, retry, and consent are Phase 7; nothing is sent here.
- `POST /diagnostics/orders/:id/cancel` and
  `POST /diagnostics/order-items/:id/cancel` need a reason and only
  work before completion.
- `GET /diagnostics/orders?patientId=&encounterId=&facilityId=&status=`
  and `GET /diagnostics/orders/:id` (result reads audited).

## Data and migration

Migration `0006_consultation_prescription_diagnostics.sql` adds the
encounter lifecycle columns and one-active-encounter index,
observation sets, note signer/amendment fields, prescription
numbering (`prescription_number_sequences`, RLS enabled and
forced, composite tenant FKs) and structured item fields, catalog
specimen/reference-range fields, specimen flow columns, and result
entry/authorization/version columns. Existing Phase 2 tables
(encounters, observations, clinical notes, prescriptions,
diagnostic catalog/orders/items/results) already carry RLS from
migration 0002.
