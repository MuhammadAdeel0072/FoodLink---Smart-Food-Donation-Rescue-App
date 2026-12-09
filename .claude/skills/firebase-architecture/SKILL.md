---
name: firebase-architecture
description: Firebase design and integration for FoodLink, covering Authentication, the Firestore data model and repositories, Cloud Functions (callable, trigger, scheduled), Storage, FCM, App Check and the Emulator Suite. Use when planning or implementing any Firebase-backed feature, data model change, Cloud Function, or local emulator setup.
---

# Firebase architecture for FoodLink

Plan document: `docs/firebase/firebase-implementation-plan.md`. Security companion
skill: `firebase-security`. Always load both for Firebase work.

## 0. Safety gates (non-negotiable)

- Develop and test **against the Emulator Suite only**.
- Never run `firebase deploy`, `firebase use <prod>`, `firebase projects:create`,
  `firestore:delete`, `auth:import`/`export` against a real project, or any change to
  IAM, billing or production data **without explicit user approval in this conversation**.
- Firebase project IDs, environments and billing are pending decision DEC-05. Ask first.
- Never put service-account keys or Admin SDK credentials in the Flutter app, the repo,
  or logs.

## 1. Responsibilities by service (SRS §8)

| Service | Owns | Must not |
|---|---|---|
| Auth | identity, email verification, reset | hold role truth by itself (use custom claims or server-written docs) |
| Firestore | records in SRS §9 | let clients write status, role, verification or quantities |
| Functions | every sensitive transition (SRS §10) | trust any client input |
| Storage | photos (`donations/{donationId}/...`), verification docs (`ngoVerifications/{uid}/...` private) | use public URLs for private docs |
| FCM | best-effort push | be the source of truth (the `notifications` docs are) |
| App Check | client attestation for Firestore, Storage, Functions | be the only control |

## 2. Data model (SRS §9; names may change, boundaries may not)

`users/{uid}` · `ngoProfiles/{uid}` · `ngoVerifications/{id}` (private) ·
`donations/{id}` (public listing fields only) · private pickup details (separate
restricted doc, referenced by `privateAddressRef`) · `donationImages/{id}` ·
`pickupRequests/{id}` · `allocations/{id}` (server-only) · `pickupEvents/{id}`
(append-only) · `distributionRecords/{id}` · `notifications/{id}` · `deviceTokens/{id}` ·
`complaints/{id}` · `reviews/{id}` · `auditLogs/{id}` (append-only, admin-read).

Modelling rules: Auth UID is the identity key. Use server timestamps and server IDs for
critical records. Compute quantities only in transactions. Define composite indexes in
`firestore.indexes.json` for each supported browse filter (FR-27/28). Paginate every
list. Never copy sensitive fields into public docs.

## 3. Cloud Functions (SRS §10, §12)

Recommended pattern for every callable:

```
1. require auth (context.auth) and App Check token
2. load users/{uid}: check role, accountStatus === active, emailVerified where required
3. validate the input schema (types, ranges, lengths); reject unknown fields
4. idempotency: check or record the client requestKey
5. db.runTransaction: re-read every involved doc, check ownership and the current state
   machine, apply quantity math, write the new state + pickupEvents + auditLogs
6. after commit: create notifications docs, then attempt FCM in a separate try/catch
   (FR-58: failure never rolls back step 5)
7. return the minimal result; map errors to HttpsError codes
```

Operations: `createDonation`, `submitPickupRequest`, `decidePickupRequest`,
`reschedulePickup` / `respondToReschedule`, `cancelRequest`, `confirmCollection`,
`recordDistribution`, `expireDonations` (scheduled), `submitNGOVerification`,
`reviewNGOVerification`, `createNotification` (internal), `moderateComplaint`,
`getAdminOverview`.

State machines must match SRS §6.2 (request) and §6.3 (donation). Write them as an
explicit transition table in Functions code and unit-test every allowed and forbidden
edge.

Language, region and runtime are pending decision DEC-09. Functions and scheduled jobs
need the Blaze plan (DEC-05).

## 4. Flutter integration

- Packages (add only when the phase starts, and tell the user): `firebase_core`,
  `firebase_auth`, `cloud_firestore`, `firebase_storage`, `cloud_functions`,
  `firebase_messaging`, `firebase_app_check`. Configure with `flutterfire configure`
  (output policy is DEC-13).
- In debug or test builds, connect to the emulators (`useAuthEmulator`,
  `useFirestoreEmulator`, `useStorageEmulator`, `useFunctionsEmulator`). Gate this behind
  a compile-time flag. Production builds must never point at the emulators, and test
  builds must never point at production.
- Repositories wrap the SDK calls and map exceptions to app failures (see
  `flutter-development`).

## 5. Emulator Suite

Target `firebase.json` emulators: auth, firestore, storage, functions, ui. Workflow:
```sh
firebase emulators:start --project demo-foodlink      # demo-* project id = no real resources
firebase emulators:exec --project demo-foodlink "npm test"   # in functions/ or a rules-test package
```
Seed data must be clearly fictional (SRS §2.4, §18).

## 6. Workflow for a new Firebase feature

1. `foodlink-srs`: collect the FR/BR/TC.
2. Design the doc shape, the reader and writer per field, and the function contract.
   Update the plan doc.
3. Write the rules first (deny-by-default), then the rules tests (`firebase-security`).
4. Implement the function and its unit and emulator tests.
5. Add the repository and Flutter wiring, with loading and error states.
6. Run the full verification and update the traceability matrix.
