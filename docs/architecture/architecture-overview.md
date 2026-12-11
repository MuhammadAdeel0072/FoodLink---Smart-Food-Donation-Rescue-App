# FoodLink — Architecture Overview

Requirements: SRS v2.0 §8 (stack, logical layers, architecture rules), §9 (data model),
§10 (functions), §12 (access contract). Open decisions: `docs/requirements/decision-register.md`.

## 1. Current architecture (Phase 1 prototype, updated 2026-12-10)

```
main.dart -> FoodLinkApp (app.dart, MaterialApp, legacy ThemeData)
   '-> WelcomeScreen -> RoleSelectionScreen -> AuthScreen -> DashboardScreen(role)
   |                                                      '-> RoleNavShell (Donor/NGO/Admin tabs)
   '-> GuestHomeScreen (Guest: Home, How it works, Food safety, Join; reads no shared data)
Screens (lib/screens/{donor,ngo,admin,guest}/...)  --use-->  DonorState (ChangeNotifier singleton)
   DonorState (library donor_state.dart)
     |-- part ngo_workflow.dart   (extension NgoWorkflow: org profile, verification,
     |                             refusal at collection, issue reports, NGO queries)
     |-- part admin_workflow.dart (extension AdminWorkflow: audit log, verification queue,
     |                             moderation, issue review, reports, admin alerts)
     |-- LocalAuthRepository     (InMemory, sync)
     |-- DonationRepository      (InMemory, sync)
     |-- PickupRequestRepository (InMemory, sync)
     '-- in-memory lists: history, notifications, verification records, issue reports,
         audit log (append-only)
```

Properties:
- No persistence; data resets on restart. Seeded demo data and accounts.
- All business rules for every role live client-side in one library
  (`lib/state/donor_state.dart` plus its two `part` files). Every state method checks
  the signed-in user's stored role, ownership and status, so hiding a button is never
  the only guard. This is still **not** server-side authorization: the same checks
  must move into Cloud Functions and Firestore/Storage rules (SRS §3.1, §8.3).
- Audit: every history event and administrator action also appends an
  `AuditLogEntry` (actor, role, action, target, from/to state, reason, time).
  In-memory, not tamper-proof.
- Repositories are abstract interfaces, which makes them a clean seam for Firebase.
  They are synchronous, though.
- UI: "Warm Rescue" design tokens (`lib/core/theme/donor_theme.dart`), with role
  component libraries under `lib/widgets/` (`donor/`, `ngo/`, `admin/`). User-facing
  strings for new work live in `lib/core/strings/`.
- Statuses (Phase B, DEC-12): donation and request statuses are stored as the SRS
  §6.3/§6.2 values and changed only through transition tables in `DonorState`
  (`_setDonationStatus`, `_moveRequest`), each change recorded in history.
- Local files (Phase B, DEC-19): donation photos and verification documents are
  picked through `services/attachment_picker.dart` (`image_picker`, `file_picker`),
  validated by content sniffing and size in `models/local_attachment.dart`, and
  kept as device paths. Firebase Storage replaces this later.
- Expiry: `processExpiry()` runs on app start, on resume (lifecycle observer in
  `lib/app.dart`) and before workflow operations; the `expireDonations`
  scheduled function replaces it later.
- Accounts (Phase C): `lib/state/account_workflow.dart` (part of `DonorState`) holds
  donor profile editing (the Demo preview was removed in Phase 5, DEC-18);
  account field rules live in
  `core/utils/validators.dart` and are shared by forms and the auth repository,
  which raises `AccountFieldError` so forms show errors beside the field. Issue
  reporting UI is shared by donors and NGOs in `screens/issues/`.
- Tests: 350 unit and widget tests against isolated `DonorState` instances.

## 2. Target architecture (SRS §8.2)

```
+------------------------- Flutter app (Android-first) -------------------------+
| Presentation: screens/widgets per role, loading/empty/offline/error states   |
| State/controllers: UI state, orchestration (approach = DEC-08)                |
| Repositories (async interfaces) -> data sources:                             |
|    AuthDataSource (firebase_auth)   FirestoreDataSource (cloud_firestore)    |
|    StorageDataSource (firebase_storage)   FunctionsClient (cloud_functions)  |
|    MessagingService (firebase_messaging)  App Check (firebase_app_check)     |
+-------------------------------------------------------------------------------+
          | permitted reads/writes (Rules)          | trusted operations (callables)
          v                                         v
+---------------------+     triggers      +---------------------------------------+
| Cloud Firestore     |<----------------->| Cloud Functions                        |
| Cloud Storage       |                   |  - role/ownership/status checks        |
| (deny-by-default    |                   |  - transactional allocation (BR-08)    |
|  Security Rules)    |                   |  - state machines §6.2/§6.3            |
+---------------------+                   |  - pickupEvents + auditLogs (BR-16)    |
                                          |  - notifications docs + FCM (FR-58)    |
                                          |  - scheduled expireDonations (FR-48)   |
                                          +---------------------------------------+
```

### Layer responsibilities

| Layer | Does | Never does |
|---|---|---|
| Presentation | Render, collect input, client validation (UX), show confirmed results | Call Firebase directly; decide trusted outcomes |
| State | Hold UI state, call repositories, map failures to messages | Hold security logic that the server doesn't also enforce |
| Repository | Wrap SDKs, serialize, map exceptions, paginate | Contain UI concerns |
| Cloud Functions | Every sensitive transition, quantity math, audit, notifications | Trust client input |
| Rules | Least-privilege direct reads/writes, field ownership | Act as the only line of defence for complex workflows |

### Trusted vs direct operations (from SRS §10, §12)

| Operation | Path |
|---|---|
| sign up / in / out, reset, verify email | Firebase Auth SDK (+ trigger or callable that creates the server-controlled `users` doc and role) |
| get/update my profile (permitted fields) | Firestore direct, rules restrict fields |
| create/update/cancel donation | Callable (`createDonation`, …) is recommended because of validation + history; a rules-validated direct write is possible only for non-sensitive fields |
| browse/get donation (public fields) | Firestore direct query, rules + query constraints |
| submit / decide / cancel / reschedule request | Callables |
| confirm collection / record distribution | Callables |
| NGO verification submit / review | Storage upload (rules) + callables |
| notifications list / mark read | Firestore direct (recipient only; `readAt` only) |
| complaints submit / resolve | Callable or validated create; resolve via callable |
| admin overview | Callable or admin-only aggregate docs |
| expiry | Scheduled function |

## 3. Status models (SRS §6.2, §6.3)

The donation and request state machines are separate, and only server code changes them.
Each must be an explicit transition table in Functions code, mirrored read-only in the
client for display. The current enums don't match yet. See the traceability matrix §4
and DEC-12.

## 4. Cross-cutting

- **Errors:** typed app failures; FR-09 messaging; FR-41 no unconfirmed success.
- **Idempotency:** client request keys on submit callables (SRS §13.3, TC-21).
- **Time:** server timestamps are authoritative. The client shows local time.
- **Localization:** centralize strings (NFR-12).
- **Pagination:** every Firestore list (NFR-05).
- **Environments:** emulator (`demo-*`) for dev and test; real projects only per DEC-05.

## 5. Proposed code layout (incremental; nothing moves without a task)

```
lib/
  core/        theme, utils, failures, constants, l10n strings
  models/      domain models (+ mappers)
  repositories/  interfaces + in-memory + firebase implementations
  services/    auth, messaging, app check bootstrap
  state/       controllers/notifiers (DEC-08)
  screens/     donor/ ngo/ admin/ shared
  widgets/     donor/ ngo/ common
functions/     Cloud Functions source + tests (DEC-09)
tests/rules/   Firestore + Storage rules tests
firestore.rules  storage.rules  firestore.indexes.json  firebase.json
```
