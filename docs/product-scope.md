# ClinicFlow Product Scope

## What ClinicFlow is

ClinicFlow helps clinics manage administrative, operational and clinical workflows from one Android application backed by a secure multi-tenant API.

Supported facility types: single-doctor chamber, multi-doctor clinic, general practice clinic, specialty clinic, polyclinic, diagnostic center, outpatient healthcare center and multi-branch clinic network.

## Application users

- Clinic owner and administrator
- Doctor
- Receptionist
- Nurse
- Diagnostic staff and lab reviewer
- Billing officer
- Auditor with read-only authorized access

Navigation and actions are filtered by role, permission and enabled clinic modules. A receptionist does not automatically see complete clinical history. A billing user does not automatically see clinical notes. A diagnostic technician does not authorize restricted results unless an approved policy permits it.

## Core workflows

1. Register a patient after searching for duplicates.
2. Book an appointment or register a walk-in patient.
3. Check in the patient and generate a queue token.
4. Call the patient into consultation.
5. Record complaint, symptoms, vitals, examination, assessment and care plan.
6. Create a signed prescription and diagnostic orders when needed.
7. Enter, review and authorize diagnostic results.
8. Create a server-calculated invoice, record payment and issue a receipt.
9. Schedule follow-up and send authorized reminders.

## Application screens

Login and MFA, organization setup, dashboard, patient directory, patient profile timeline, appointment calendar, queue management, doctor workspace, prescription builder, diagnostics, billing, reports, staff, departments, rooms and settings.

Design direction: premium navy and teal medical identity, Inter-style readable typography, Bangla and English, large-text support, clear status labels that never rely on colour alone, and calm subtle motion that never obscures medical data.

## Definition of done

A feature is complete only when its workflow works end to end, backend validation and permission checks exist, loading, empty, error and offline states are handled, automated tests pass, accessibility is checked, audit requirements are satisfied, documentation is updated and CI passes.

A finished-looking screen alone is never complete.
