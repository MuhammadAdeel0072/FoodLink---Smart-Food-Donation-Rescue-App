# FoodLink — Firebase Implementation Plan

> **Superseded in part (2026-12-12 Spark scope decision).**
> FoodLink is a university semester project / academic demo on the
> free Spark plan: no Blaze, no Cloud Functions deployment, no
> Storage bucket, no custom claims. Where this document describes
> Blaze/Functions/claims/Storage as required or pending deployment,
> it is historical. Current design and status:
> `final-report.md` (READY FOR ACADEMIC DEMO SETUP).


Status: **final (Phase 10, 2026-12-11) — Phases 0–9 implemented
in code, rules and Functions source and pushed to `main`
(HEAD `1252978b`); Phase 10 acceptance verification complete in
the build VM. Nothing is deployed.** Final status per
`final-report.md` (historical label, superseded — see banner above): **BLOCKED BY OWNER APPROVAL OR BILLING** —
Firestore/Storage rules undeployed, Cloud Functions undeployed
(Blaze + DEC-09 pending explicit owner approval), trusted role
provisioning therefore not operational (registered users cannot
sign back in after logout until provisioned), FCM delivery not
operational, emulator rules tests written but not yet run
(Windows). The Firebase project `foodlink-donor-app-2026` is
configured in the repo (FlutterFire; `lib/firebase_options.dart`
and `android/app/google-services.json` committed per DEC-13);
whether it serves as Dev or Prod is still to confirm (DEC-05
remnant, with backup approach and deployment owner). Decided
2026-12-11: DEC-05 (separate dev/prod; no Blaze/Functions deploy
without owner approval), DEC-06 (owner-only Admin provisioning),
DEC-10 (Option C — `users/{uid}.role` source of truth, claim
mirror), DEC-13 (client config committed), DEC-18 (demo removed).
See `final-report.md` for the 17-item report, workflow coverage
verdicts, pending decisions, and the owner deployment checklist
in order. Sections below are the original plan; where they differ
from the as-built docs (`firestore-profiles.md`,
`pickup-requests.md`, `storage.md`, `security-audit.md`,
`notifications.md`), the as-built docs win.

## 1. Environments

| Env | Purpose | Project ID |
|---|---|---|
| Local | Development and all automated tests | `demo-foodlink` (Emulator Suite; `demo-` IDs can't reach real resources) |
| Dev / Demo | Shared demo for the instructor | Separate from prod (DEC-05, decided 2026-12-11); project ID to be created/named — `foodlink-donor-app-2026` is the project already configured by FlutterFire; confirm whether it serves as Dev or Prod when the second environment is created. |
| Prod | Pilot, if any | Separate from dev (DEC-05, decided 2026-12-11); project ID to be created/named. |

Claude never creates projects, selects aliases, or deploys without explicit approval.

## 2. Setup steps (when Phase P2 is approved)

1. Decide DEC-09 (still pending). DEC-05 (env separation), DEC-10 and DEC-13 are decided 2026-12-11; DEC-05 billing (Blaze) still needs explicit owner approval before any Functions deploy.
2. `firebase init` (emulators: auth, firestore, storage, functions, ui; firestore rules
   and indexes; storage rules; functions). Review every generated file.
3. `firebase_core` is already added (86bd693). Add `firebase_auth`,
   `cloud_firestore`, `firebase_storage`, `cloud_functions`, plus
   `firebase_messaging` and `firebase_app_check` in later phases.
4. `flutterfire configure` is already done for `foodlink-donor-app-2026` (86bd693); outputs committed per DEC-13. Re-run it only when the second environment's project is created.
5. Emulator wiring in Flutter behind a compile-time flag (`--dart-define=USE_EMULATORS=true`).
6. Write deny-all `firestore.rules` and `storage.rules` first, then open access
   collection by collection with tests.

## 3. Data model (SRS §9)

Field names follow the SRS. **C** = client may write (under rules), **S** = server only.

| Collection | Key fields | Writers | Readers |
|---|---|---|---|
| `users/{uid}` | displayName (C), phone (C), email (S), role (S), accountStatus (S), emailVerified (S), createdAt/updatedAt (S) | owner (C fields), server | owner, admin |
| `ngoProfiles/{uid}` | organizationName, contactPerson, officialEmail, phone, address, serviceArea, description (C); verificationStatus (S) | owner, server | owner, admin; public subset to donors reviewing requests (FR-16) |
| `ngoVerifications/{id}` | ngoUid, documentStoragePaths, submittedAt, status, reviewerUid, reviewedAt, decisionReason | server | owner NGO, admin |
| `donations/{id}` | donorUid, foodName, category, foodType, totalQuantity, unit, divisible, reservedQuantity (S), collectedQuantity (S), remainingQuantity (S), safeUseDeadline, pickupStart, pickupEnd, generalArea, privateAddressRef (S), storageMethod, ingredients, allergens, packagingCondition, declarationAccepted, status (S), createdAt (S) | server via `createDonation` etc. | owner, verified active NGOs (eligible only), admin |
| `donationPrivate/{donationId}` (name TBD) | exact address, pickup instructions, donor contact | server | owner donor; NGO with active approved request; admin |
| `donationImages/{id}` | donationId, donorUid, storagePath, contentType, sizeBytes, createdAt | server (after upload validation) | as donation |
| `pickupRequests/{id}` | donationId, ngoUid, requestedQuantity, proposedPickupTime, confirmedPickupTime, status, reason, createdAt, updatedAt | server | donor owner, requesting NGO, admin |
| `allocations/{id}` | donationId, requestId, ngoUid, reservedQuantity, collectedQuantity, allocationStatus | server (transactions) | participants, admin |
| `pickupEvents/{id}` | requestId, eventType, actorUid, eventAt, quantity, reason, notes | server, append-only | participants, admin |
| `distributionRecords/{id}` | requestId, ngoUid, quantityDistributed, quantityRemaining, beneficiaryCount, distributionAt, exceptionReason | server (validated) | NGO, donor (summary), admin |
| `notifications/{id}` | recipientUid, type, title, body, relatedEntityId, readAt, createdAt | server; recipient updates `readAt` only | recipient |
| `deviceTokens/{id}` | uid, token, platform, updatedAt | owner | owner, server |
| `complaints/{id}` | reporterUid, relatedDonationId, relatedRequestId, category, description, status, assignedAdminUid, resolution, createdAt, resolvedAt | reporter create; server/admin resolve | reporter, admin |
| `reviews/{id}` (Could) | transactionId, authorUid, subjectUid, rating, comment, moderationStatus, createdAt | server-validated | per moderation |
| `auditLogs/{id}` | actorUid, actorRole, action, entityType, entityId, timestamp, reason, metadata | server, append-only | admin |

Indexes: define composite indexes for browse (`status` + `safeUseDeadline`, `+ category`,
`+ generalArea`), request lists (`ngoUid` + `createdAt`, `donationId` + `status`),
notifications (`recipientUid` + `createdAt`), and admin lists. Paginate with `limit` +
`startAfter`.

## 4. Cloud Functions (SRS §10)

| Function | Type | Caller | Core checks | Writes (one transaction) |
|---|---|---|---|---|
| onUserCreate / `completeRegistration` | Auth trigger or callable | new user | role ∈ {donor, ngo} only | `users`, `ngoProfiles` (Draft) |
| `createDonation` / `updateDonation` / `cancelDonation` | callable | donor owner | active, verified email (TBD), BR-01 fields, declaration, editable state | donation (+ private doc), pickupEvents/history, audit |
| `submitPickupRequest` | callable | NGO | verified + active (BR-04), eligible donation, 0 < qty ≤ remaining (BR-05), no duplicate, idempotency key | request (Pending), event, notification to donor |
| `decidePickupRequest` | callable | donor owner | pending, divisibility rules BR-06/07, re-read quantities (BR-08) | request status, allocation, donation quantities/status, event, audit, notification |
| `reschedulePickup` / `respondToReschedule` | callable | participant | state allows, other party confirms | request times, event, notification |
| `cancelRequest` | callable | participant | reason required (BR-13), state allows | request status, allocation release, donation quantities, event, notification |
| `confirmCollection` | callable | assigned NGO | approved/scheduled, 0 ≤ qty ≤ approved (BR-12), optional code (DEC-03) | request Collected, allocation, donation, event, notification |
| `recordDistribution` | callable | assigned NGO | collected (BR-11), quantity reconciliation | distributionRecord, request Delivered/closed, donation Completed when all done |
| `reportNoShow` / `openDispute` | callable | participant | after window (FR-46) | request status, event, admin flag |
| `expireDonations` | scheduled | system | deadline/cutoff policy (DEC-04) | donation/request Expired, release/flag, events, notifications |
| `submitNGOVerification` | callable | NGO owner | files in own private path, required fields | ngoVerifications (Pending Review), profile status |
| `reviewNGOVerification` | callable | admin | reason, reviewer, timestamp (FR-23) | verification, profile status, claims (DEC-10), audit, notification |
| `setAccountStatus` | callable | admin | reason (FR-66), can't suspend self/last admin | users.accountStatus, claims/disable, audit |
| `moderateListing` / `moderateComplaint` | callable | admin | reason (FR-62) | donation Under Review/hidden, complaint status, audit |
| `getAdminOverview` | callable | admin | — | read-only aggregates (FR-54, FR-69) |
| notification helper | internal | — | no private data (FR-59) | `notifications` doc, then FCM attempt in try/catch (FR-58) |

## 5. Storage layout (DEC-19 for limits)

```
donations/{donationId}/images/{imageId}       owner donor write; image/* only; size limit
ngoVerifications/{ngoUid}/{submissionId}/{f}  owner write; owner + admin read; pdf/images; size limit
```

## 6. FCM and App Check

- `deviceTokens` are managed by the owner. Functions send to the recipient's tokens and
  prune invalid ones. Payloads carry type + entity id + generic text only.
- App Check: Play Integrity on Android release builds, the debug provider in debug.
  Enforce on Firestore, Storage and Functions once stable (SRS §13.3).

## 7. Backup and retention

NFR-13 (export/restore procedure) and NFR-14 (retention) are documented after DEC-05 and
DEC-15 are decided.
