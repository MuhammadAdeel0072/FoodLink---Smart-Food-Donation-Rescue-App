# Phase C — Finish role functionality (implementation notes)

Date: 2026-12-10 · Branch: `main` (uncommitted) · Baseline: Phase B, 314 tests.
Result: 350 tests passing (36 new in `test/phase_c_test.dart`), analyzer unchanged
(37 pre-existing infos in `lib/` and `test/`).

Everything below is **local prototype behaviour**: data is in memory for one app
run, all checks run on the device, and nothing is secure authentication. Items
marked *backend* need Firebase Auth, Firestore rules and Cloud Functions (P2–P4).

## Task 1 — Donor issue reporting (FR-60, FR-61)

| Item | Status |
|---|---|
| Report action on donor donation details and request details (flag icon), Profile → My reports | Implemented |
| Shared form `screens/issues/issue_report_screens.dart`: category, donation picker, pickup picker, description, validation beside fields, double-tap guard | Implemented |
| Confirmation with a unique reference (`RPT-nnnn`), My reports list, report details with status history and administrator outcome | Implemented |
| Reporter, related donation/request, category, description and time recorded | Implemented |
| Ownership: own donations (donor), browsable or requested listings (NGO), own pickups only; account reports carry no related IDs; identical resend refused | Implemented (client-side; *backend* rules later) |
| Privacy: only the reporter and administrators can open a report; admin notes are internal | Implemented (client-side) |
| Admin review workflow (existing) connected; complaint and dispute kept separate | Implemented: `opensDispute` links a transaction report to the §6.2 Disputed status it opened; only that report can cancel the pickup |

## Task 2 — Profile editing (FR-06, FR-20, FR-04)

| Item | Status |
|---|---|
| Donor: name, phone (optional, validated), donor type; saved through `updateDonorProfile` (was a direct repository call); history + audit without the phone value | Implemented |
| NGO: existing full organisation form; read-only sign-in email and verification status; changed-field history; admins alerted when a pending/verified NGO changes name, official email or address | Implemented |
| Admin: name and optional phone validated with the shared rules | Implemented |
| Protected fields (email, role, account status, verification, sample flag) cannot change; one account cannot edit another | Implemented (client-side; *backend* rules later) |
| Unsaved-changes prompt on Cancel and back; failed save keeps input; errors beside fields | Implemented |

## Task 3 — Registration errors (FR-01, FR-09)

| Item | Status |
|---|---|
| Shared field rules (`Validators.validateAccountName`, `validateOptionalPhone`, `validateNewPassword`) in the form and the repository | Implemented |
| Repository errors are `AccountFieldError(field, message)` and shown beside the field; input kept; nothing stored on failure | Implemented |
| NGO sign-up: "Organisation name" and required "Organisation phone"; longer password | Implemented |
| Duplicate email refused with a message that describes no account | Implemented |
| Unexpected failures show a generic message | Implemented |
| Unique account IDs (millisecond collision fixed) | Implemented |
| Email verification, password reset, hashed passwords, server-side checks | **Not implemented** (*backend*, FR-03) |

## Task 4 — Demo login (DEC-18 interim)

| Item | Status |
|---|---|
| "View Demo" button and the demo-credentials panel removed from the login form; login role selector (which had no effect) removed | Implemented |
| Separate "Demo preview (sample data)" on the welcome screen → `DemoPreviewScreen` explaining sample data, one entry per role | Implemented |
| Seeded accounts flagged `isSampleAccount`; banner "Demo preview · sample data, not a real account" in every role shell; "Sample account (demo)" on NGO profile and admin user screens | Implemented |
| Sample NGOs only "Verified (demo)" | Implemented (existing, now tested for every sample NGO) |
| `startDemoPreview` signs in to sample accounts only, refuses suspended ones, changes no account record; all role and verification checks still apply | Implemented |
| Sample accounts still have plain-text passwords and two use real-looking `gmail.com` addresses (kept because tests and earlier docs use them) | Limitation; decide under DEC-18 |

## Task 5 — Workflow audit: gaps found and fixed

1. "Resolve and cancel pickup" was offered on a donation report about a disputed
   pickup; it closed the report and silently left the pickup disputed. Now only the
   transaction report behind the dispute offers it, and the state refuses otherwise.
2. The admin issue screen said "disputed until resolved" for any open transaction
   report, even about a pending or finished pickup. It now uses `opensDispute`.
3. Donation reports were not ownership-checked; any donation ID was accepted.
4. Account reports could carry donation/request IDs.
5. Double-tapping Submit could create duplicate reports.
6. Donors could not pick a donation in the report form (only requests).
7. Donor profile editing bypassed the state layer, did not validate the phone and
   left no history or audit.
8. NGO profile changes recorded no detail and did not alert administrators.
9. Registration IDs could collide within one millisecond (Phase A limitation).
10. Admin account creation did not validate email, phone or password strength, and
    its IDs could collide.
11. The login role selector did nothing; the Admin role card said "View FoodLink
    activity" although it opens a login.
12. Traceability matrix BR-10 was still marked ❌ after Phase B implemented it.

## Known limitations and remaining SRS work

- No Firebase: FR-01/02/03 (secure auth, email verification, password reset),
  NFR-02 security rules, NFR-04 server-validated data, server timestamps and
  trusted functions are all outstanding (P2–P4).
- Reports have no evidence attachments, no admin assignment field
  (`assignedAdminUid` in SRS §9), and are not persisted.
- Profile editing cannot change the sign-in email (needs Firebase Auth re-verification).
- FR-56 push notifications, FR-63 reviews, NFR-05 pagination, NFR-07 device
  testing, NFR-13 backup, NFR-14 retention (DEC-15) remain not implemented.
- Pending decisions unchanged: DEC-02, DEC-05, DEC-06, DEC-07, DEC-08, DEC-10,
  DEC-13, DEC-15, DEC-18 (Firebase phase) and the others marked PENDING in the
  decision register.
