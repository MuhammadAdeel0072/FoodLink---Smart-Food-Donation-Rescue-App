# FoodLink — Firebase Implementation Final Report (Phase 10)

Date: 2026-12-11; production-release status update 2026-12-12.
Repository:
`MuhammadAdeel0072/FoodLink---Smart-Food-Donation-Rescue-App`, branch
`main`, HEAD at original report time `1252978b` (Phase 9) plus the
Phase 10 change set (see §14). Firebase projects (DEC-05):
production `foodlink-donor-app-2026`, development
`foodlink-donor-app-dev-2026`; emulator project `demo-foodlink`.
`.firebaserc` aliases `prod`/`dev` with `default` = dev, so a bare
deploy never targets production.

## Final status

**BLOCKED BY OWNER APPROVAL OR BILLING**

Justification, from evidence rather than optimism: Phases 0–9 are
implemented in code, rules, Functions source and tests, and Phase 10
acceptance verification passes in the build VM (§11–§13). The
production-release code fixes are also done (next paragraph). But
the critical workflows do **not** yet work against the live
projects: Firestore/Storage rules and indexes are undeployed,
Cloud Functions are undeployed (Blaze billing still needs owner
approval; DEC-09 region provisional pending the Firestore/bucket
location check), trusted role provisioning therefore cannot run
until Functions deploy (a newly registered user cannot sign back
in after logout — the deliberate fail-closed boundary), existing
accounts' custom claims are not yet backfilled, and FCM delivery
is not operational. Those unblock only with the owner actions in
§15–§16, in the order given in the deployment checklist at the
end. This is therefore not "fully implemented and verified", and
more than Console setup alone: it needs the owner's
billing/deployment approval, then live verification. The label
above stays until Blaze, deployment and live verification are
done.

Production-release code fixes (done in code, undeployed):
donor/unverified-NGO browse query scoping so `loadDonations`
matches the donations read rule; device-token platform values
lowercased (`ios`/`macos`) to match the rules; the app now calls
`completeRegistration` and `syncEmailVerified` (registration no
longer dead-ends after logout once Functions deploy);
`provisionAdmin` binds the `OWNER_UID` secret via `defineSecret`
+ `secrets: [...]`; Functions engines moved to Node 22
(firebase-admin 14.6.0 requires ≥22; Node 20 runtime
decommissioned); full custom-claims mirroring
(`{role, accountStatus, verificationStatus}`, DEC-10) in every
trusted writer plus the `storage.rules` verified-NGO read
rewritten to claims, fixing the production 2-document limit
(§7, `storage.md`); `firestore.indexes.json` created (single
composite `donations(status ASC, safeUseDeadline ASC)`) and wired
in `firebase.json`; `.firebaserc` added (default = dev). No
Hosting was added.

Proven in VM vs static-only vs deployment-blocked is distinguished
throughout; §13 states the emulator position honestly.

## 1. Completed phases

All implemented in-repo and pushed to `main` (hashes in §14):

- **Phase 0** — approved decisions recorded (decision register +
  implementation plan).
- **Phase 1** — Firebase Auth foundation: async `AuthRepository`,
  `FirebaseAuthRepository`, Firebase UID as stable ID, plaintext
  password removed from `UserModel`, in-memory repo kept as test fake.
- **Phase 2** — auth gate + navigation: loading/signed-out/signed-in
  routing, unresolvable role fails closed with a visible error state,
  logout driven by the auth stream, sample auto-login removed,
  guest = signed-out path.
- **Phase 3** — email verification + password reset; NGO pickup
  requests require verified email, kept separate from NGO
  verification; reset never reveals whether an email exists.
- **Phase 4** — Firestore profiles + trusted roles:
  `users/{uid}.role` source of truth (DEC-10 Option C), fail-closed
  role resolution, deny-by-default `firestore.rules`, Cloud Functions
  source/tests/docs (not deployed).
- **Phase 5** — donations in Firestore with donor-ownership enforced
  in repository + rules; production demo bypass removed (DEC-18);
  in-app Admin creation removed (DEC-06); sample users test-only.
- **Phase 6** — pickup requests + donor approval in Firestore:
  eligibility, duplicate lock, allocations/counters,
  exclusive-claim/no-over-allocation, approval-time recheck,
  `donationPrivate` exact address (approved NGO only), pickup code,
  auditable `pickupEvents`, Admin monitoring-only.
- **Phase 7** — Firebase Storage food images (DEC-19 limits),
  `storage.rules` deny-by-default, orphan cleanup.
- **Phase 8** — security rules + authorization audit
  (`security-audit.md`): verdict before fixes was "rules not safe to
  deploy" (2 Critical, 13 High, 11 Medium, 1 Low, 1 doc-drift);
  findings fixed in-repo with regression tests; residuals recorded.
- **Phase 9** — FCM notifications (`notifications.md`): client token
  registration, `deviceTokens`, trusted-delivery Functions source,
  generic payloads. Delivery **not operational** until deployed.
- **Phase 10** — this final integration/acceptance pass: workflow
  coverage audit, logout→re-login persistence integration tests,
  full automated verification, dependency + secrets inspection,
  this report. (Push pending owner approval at writing.)

## 2. Partially completed phases

- **Phase 4 (trusted provisioning):** code/rules/Functions source
  complete and the app now calls `completeRegistration` +
  `syncEmailVerified`; operationally partial until Functions
  deploy (Blaze) — interim provisioning is the owner Admin-SDK
  script (`admin-provisioning.md`), and existing accounts need
  the claims backfill (`functions/README.md`).
- **Phase 6 (race-proofing):** eligibility/lock/counter-delta/
  transition rules encoded client+rules; full counter derivation
  under concurrency and approval-time Auth-email recheck wait for
  Functions deployment.
- **Phase 8 (rules proof):** fixes + static invariant tests proven;
  engine enforcement unproven until the emulator suites run (§13).
- **Phase 9 (notifications):** client + delivery source complete;
  no push has ever been delivered; iOS/APNs setup outstanding.
- App Check remains plan-only (never in phase scope). NGO
  verification-document Storage upload is decided (DEC-19) but has
  no Storage path yet (catch-all denies). General issue reports
  without a related donation/request remain session-only.

## 3. Blocked phases and exact reasons

No phase is blocked in implementation. Deployment is blocked by:

1. **Blaze billing approval (DEC-05)** — required to deploy Cloud
   Functions (and scheduled jobs); explicitly not enabled without
   owner approval. Blocks trusted provisioning, claims mirroring,
   scheduled expiry, FCM delivery, server audit.
2. **DEC-09 region provisional** — TypeScript + Node 22 decided
   (decision register); region is provisionally asia-south1
   pending confirmation of the Firestore database and Storage
   bucket locations. If they differ, change the one
   `setGlobalOptions` line and the client provisioner region
   before deploying, or callables fail.
3. **Rules/indexes deployment is owner-only** — Firestore rules,
   `firestore.indexes.json` and Storage rules undeployed (dev
   first); production is governed by whatever rules already
   exist in `foodlink-donor-app-2026` (not inspected or changed).
   Storage rules must not deploy to a project before that
   project's claims backfill.
4. **Emulator verification not run in this VM** — the suite
   cannot run here (§13); must pass on Windows before rules
   deploy. Null-field and download-token behaviours additionally
   need dev-project verification (`storage.md`).
5. **DEC-05 remnants** — backup approach and deployment owner
   (project identities are settled: prod
   `foodlink-donor-app-2026`, dev
   `foodlink-donor-app-dev-2026`, default alias dev).
6. **Pending decisions** (reported, not decided here): DEC-01 pilot
   city/testers, DEC-02 food categories, DEC-07 food-handling
   guidance/legal, DEC-09 region (above), DEC-11 `legacy/` disposition,
   DEC-14 stale `pubspec.lock` item (may be moot), DEC-15
   retention/deletion, DEC-16 branch strategy (register text
   predates direct-to-main), DEC-17 theme consolidation, DEC-20
   donor notification placement, DEC-21 guest scope; DEC-06 remnant
   (any-Admin vs designated NGO approver — interim any Admin).

## 4. All changed files (per phase, summarized)

Snapshot-push commits on `main`; file counts from the commits:

| Phase | Commit | Files | Summary |
|---|---|---|---|
| 0 | `2225b8f6` | 2 | decision register + implementation plan |
| 1 | `e98d8ce9` | 40 | async auth contract, Firebase repo, test fake, screens migrated |
| 2 | `2a19f07` + `81ba36a` | 23 + 2 | auth gate, logout via stream, gate error state |
| 3 | `e289ce32` | 17 | email verification/reset, NGO email gate, banner |
| 4 | `8f66093` | 30 | Firestore profiles, `firestore.rules`, `functions/` source |
| 5 | `b24d8a95` + `864632fa` + `ae3b0063` | 45 + 1 + 1 | Firestore donations, demo/Admin-creation removal (2 deletions) |
| 6 | `ba1bd382` | 22 | pickup requests/allocations/private docs/events |
| 7 | `9dc1151d` | 24 | Storage images, `storage.rules` |
| 8 | `74636847` | 50 | audit fixes across rules/Dart/Functions, `tests/rules/`, audit doc |
| 9 | `1252978b` | 28 | FCM client, `deviceTokens`, delivery Functions source |
| 10 | (this change) | 5 | `test/phase10_integration_test.dart` (new), this report (new), implementation-plan status, stale-doc corrections in `firestore-rules.md` + `firestore-profiles.md` |

No deletions in Phase 10. The decision register was not modified by
any implementation phase (last touched by the Phase 0 commit).

## 5. New dependencies

App (`pubspec.yaml`, resolved in `pubspec.lock`, 90 packages; Firebase
family internally coherent, each at its constraint floor with
matching platform-interface/web companions):

- `firebase_core ^5.2.0` (5.2.0), `firebase_auth ^7.1.0` (7.1.0),
  `cloud_firestore ^7.2.0` (7.2.0), `firebase_storage ^14.1.0`
  (14.1.0), `firebase_messaging ^17.1.0` (17.1.0)
- pre-existing: `cupertino_icons ^1.0.8`, `image_picker ^1.2.4`,
  `file_picker ^13.6.1`
- dev: `flutter_lints ^6.0.0`, `firebase_core_platform_interface
  ^8.2.0`, `firebase_auth_platform_interface ^9.2.0`,
  `fake_cloud_firestore ^4.5.0`
- Note: lockfile resolved with Dart ≥3.14/Flutter ≥3.47 (build VM
  Flutter 3.50.2); a Dart 3.13 toolchain would re-resolve.

Functions (`functions/package.json`, lockfile present):
`firebase-admin ^14.6.0`, `firebase-functions ^7.4.0`, dev
`typescript ^5.6.0` (5.9.3); `engines.node: "22"` (DEC-09:
firebase-admin 14.6.0 requires Node ≥22 and the Node 20 runtime
is decommissioned).

Rules tests (`tests/rules/package.json`, no lockfile tracked):
dev `@firebase/rules-unit-testing ^4.0.1`, `firebase ^11.0.0`,
Node ≥20. Windows-install only.

## 6. Firestore collection structure

16 collections + 1 subcollection, all deny-by-default, deletes
denied, trusted fields never client-writable:

- `users/{uid}` — client fields (displayName, phone, email
  create-only, donorType); trusted `role`, `accountStatus`,
  `emailVerified` mirror.
- `ngoProfiles/{uid}` — client org fields; trusted
  `verificationStatus`.
- `ngoVerifications/{id}`, `auditLogs/{id}` — server-only writes.
- `donations/{id}` — general area only, never exact
  address/contact; counters allocated/reserved/collected/remaining;
  `imageRefs` storage paths (≤5); DEC-12 statuses.
- `pickupRequests/{id}` — never code/instructions keys; DEC-12
  request statuses.
- `activePickupRequests/{donationId}_{ngoUid}` — duplicate lock.
- `allocations/{requestId}` — created in the approval batch.
- `donationPrivate/{donationId}` + `approvedNgos/{ngoUid}` marker —
  exact address/instructions/contact, approved NGO only.
- `pickupRequestPrivate/{requestId}` — pickup code + instructions;
  donor/Admin read only, never NGO.
- `pickupCodeAttempts/{requestId}` — NGO guesses, capped at 5.
- `pickupEvents/{id}` — append-only audit history, no private keys.
- `notifications/{id}` — in-app records; Admin alerts role-addressed.
- `distributionRecords/{requestId}` — create-only, exact match.
- `deviceTokens/{id}` — own-token only. `pushDeliveries/{id}` —
  server-only idempotency claims.

Plan-only, not built: `donationImages`, `complaints`, `reviews`
collections (images are `imageRefs` paths; issue reports
session-only). `firestore.indexes.json` now exists with the single
genuine composite index, `donations(status ASC, safeUseDeadline
ASC)` for the expiry sweep (`fieldOverrides: []`), wired as
`firestore.indexes` in `firebase.json`; deploying it is
owner-only, dev first.

## 7. Storage structure

`donations/{donorUid}/{donationId}/images/{imageId}.jpg|png` only,
plus deny catch-all. UID segment lets rules prove ownership from the
path (documented deviation from plan §5); Phase 8 additionally
cross-reads Firestore. Verified-NGO reads authorise from mirrored
custom claims (DEC-10) so every success path reads ≤2 unique
Firestore documents, the production Storage limit (open listing 1,
closed-with-lock 2; owner/admin ≤2 with document checks kept) —
enumeration, ~1h photo-only revocation lag and the
backfill-before-deploy requirement are in `storage.md`. DEC-19:
JPEG/PNG, ≤5 MB, ≤5 per donation
(count enforced app-side + `imageRefs` bound; not expressible in
Storage rules). `imageRefs` stores paths, never URLs/binaries;
display via authenticated byte download (no `getDownloadURL()`
anywhere in `lib/`, test-pinned). EXIF/XMP stripped on upload.
Orphan cleanup on replace/remove/cancel; Admin hide/remove retains
photos (permanent-removal cleanup deferred to trusted logic).
NGO verification documents have no Storage path yet.

## 8. Security rules implemented

`firestore.rules` + `storage.rules`: deny-by-default catch-alls, no
permissive dev rules, deletes denied, trusted fields immutable to
clients, Admin = mirrored claim **and** active Admin document
(fail-closed until Functions mirror claims), Admin monitoring-only,
eligibility rechecked at create/approve/confirm/collect/private-read,
duplicate lock + exact counter deltas bound to the causing request
(`lastWorkflowRequestId`), per-branch field allowlists, terminal
cleanup after-states, pickup-code attempt cap with immutable code,
event/notification impersonation and spam binding, scheduling
window validation, field/type/cap/enum validation, guest
existence-oracle closed, Storage ownership/type/size/extension/
metadata rules with referenced-image reads. Full findings,
residuals and accepted interim boundaries: `security-audit.md`.
Rules are **written, not deployed**; engine enforcement is proven
only when the emulator suites pass (§13).

## 9. Cloud Functions implemented

17 functions, source/tests/docs only, **not deployed**
(`functions/src/index.ts` + `validation.ts` pure logic):

- Callable (13): `completeRegistration`, `syncEmailVerified`,
  `reviewNGOVerification`,
  `setAccountStatus`, `provisionAdmin`, `submitPickupRequest`,
  `decidePickupRequest`, `confirmPickup`, `cancelPickupRequest`,
  `confirmHandover`, `confirmCollection`, `refuseCollection`,
  `recordDistribution`.
- Scheduled (2): `expireDonations` (every 15 min),
  `pruneDeviceTokens` (weekly).
- Firestore triggers (2): `sendPushForNotification`
  (`notifications/{id}`), `cleanupDeviceToken` (`deviceTokens/{id}`).

Handler wiring is type-checked and reviewed by reading; behaviour
is exercised end-to-end only after deployment, together with client
callable wiring and rules denying direct workflow writes (the
three-part landing in `functions/README.md`). Plan-only functions
(`createDonation`, reschedule/dispute/moderation callables, etc.)
are not in the as-built list.

## 10. Notifications implemented

In-app notifications persisted in `notifications/{id}` across the
workflow (25-type catalogue mirrored Dart ↔ Functions; unknown
types never pushed). FCM client: permission-gated token
registration on sign-in, refresh replacement, logout cleanup,
foreground SnackBar with View, tap routing, Android channel
`foodlink_default`. Trusted delivery source:
`sendPushForNotification` → `pushDeliveries` at-most-once claim →
recipients from trusted user docs → multicast; generic payload +
routing data only, never address/phone/code; client never sends or
names recipients. **Not operational**: nothing deployed, no push
ever delivered, iOS/APNs setup outstanding (§15). No preferences,
quiet hours, rich media, or topics. App Check plan-only.

## 11. Test totals and failures

Phase 10 verification in the build VM (Flutter 3.50.2 / Dart 3.14.2),
sequential runs:

- Baseline at `1252978b`: **567/567 Flutter tests pass**;
  Functions **32/32**.
- Final (after Phase 10 additions): **569/569 Flutter tests pass**
  (+2 new, below); Functions **32/32**. Zero failures; no existing
  test weakened or deleted in Phase 10.
- New in Phase 10 (`test/phase10_integration_test.dart`):
  "Workflow A: donor donation and photo survive logout and
  re-login" and "Workflow B: NGO request and approval notification
  survive logout and re-login" — the two persistence gaps the
  coverage audit found (fresh state instance over the same fake
  backend; fakes only, no live project).
- Workflow coverage verdicts (existing named tests per step were
  audited; summary): A Donor — covered, except donor
  profile-completeness has no state/gate in code (editing covered;
  NGO equivalent covered) and live persistence is fake-proven only.
  B NGO — covered; trusted provisioning handlers
  (`completeRegistration`, `provisionAdmin`) are simulated in tests,
  never invoked (validation helpers unit-tested; handler proof is
  deployment-blocked). C Admin — covered, including multi-layer
  absence proof of any public Admin registration route and
  monitoring-only. D Guest — covered for private-data protection
  and sign-in gating; permitted-public-content assertions are thin
  by design (no public listing browse exists). Cross-role chains
  exist in `guest_admin_ui_test.dart`, `ngo_test.dart`,
  `phase6_state_test.dart`. No `integration_test/` directory; no
  test touches a live Firebase project — real-project steps are
  listed in the deployment checklist.

## 12. Analyzer results

`flutter analyze`: **125 info, 0 errors, 0 warnings** at baseline and
final (Phase 10 introduced none). The owner's brief cites a 117-info
baseline — that was Phase 1; infos grew with new files in the same
pre-existing classes (`deprecated_member_use` material import,
`prefer_initializing_formals`). None are new regressions.
`flutter pub get` resolves cleanly (9 packages have newer
incompatible versions available; constraints coherent, §5).

## 13. Firebase Emulator verification

**Not run.** The build VM has no Firebase CLI and no Java
(verified Phase 10), so the Emulator Suite cannot run here and no
emulator verification is claimed. Written and syntax-checked:
`tests/rules/` — 170 declared cases (`firestore.test.js` 113,
`workflow.test.js` 34, `storage.test.js` 23; loops may expand the
runtime count). Rule syntax, forward references and
document-access-call limits are unverified until the Windows run in
§17. A full-workflow `PERMISSION_DENIED` there is a real signal —
fix the rule branch, never loosen rules in the Console.

## 14. Git commits and push status

Direct-to-`main` per owner workflow; every phase verified before
push; pushes approval-gated. On `main`: `2225b8f6` (P0),
`e98d8ce9` (P1), `2a19f07` + `81ba36a` (P2), `e289ce32` (P3),
`8f66093` (P4), `b24d8a95` + `864632fa` + `ae3b0063` (P5),
`ba1bd382` (P6), `9dc1151d` (P7), `74636847` (P8), `1252978b`
(P9). Phase 10 change set (5 files, §4) is uncommitted in the
working copy at writing, awaiting verification + owner approval to
push. Secrets/diff inspection (Phase 10): no tracked `.env`,
service-account, key or credential files; no private-key material;
API-key hits are only the DEC-13 client config
(`lib/firebase_options.dart`, `android/app/google-services.json`,
intended); no hardcoded credentials in `lib/`; no
`createAdminAccount` or demo entry in production code (debug-gated
sample helpers remain on the test fake and in seed code that
production never enables — unreachable in release paths); rules
contain no `allow …: if true`; decision register untouched since
Phase 0.

## 15. Required manual Firebase Console actions

In deployment-checklist order (below): environments are named
(prod `foodlink-donor-app-2026`, dev
`foodlink-donor-app-dev-2026`, `.firebaserc` default = dev);
decide Firestore backup approach; confirm Firestore/bucket
locations (DEC-09 region check) and that the Storage bucket
exists in each project (creating it is a Console action, may
need Blaze); Blaze upgrade (owner approval only);
`firebase functions:secrets:set OWNER_UID` once per project;
backfill existing accounts' claims per project before deploying
storage rules there; verify custom claims, Auth Disabled state
after suspension, and Cloud Scheduler jobs; set Console password
policy to the decided policy; deploy `firestore.indexes.json`
(§6) with the Firestore rules, dev first; iOS/APNs —
APNs Auth Key upload (needs Mac + Apple Developer account; never
commit the `.p8`), Xcode push capability, physical-iPhone verify.
Android needs no Console change beyond the existing registration;
verify on a real Android 13+ device. Never edit rules in the
Console without copying back to the repo.

## 16. Remaining billing requirements

Blaze (pay-as-you-go) is required for Cloud Functions deployment
and its scheduled jobs, and possibly Storage bucket creation. It
has **not** been enabled and must not be without explicit owner
approval (DEC-05). DEC-09 language/runtime are decided
(TypeScript, Node 22); only the region check remains. FCM itself
needs no separate billing step. No other paid service is used.

## 17. Exact Windows commands for final local verification

```powershell
cd D:\FoodLink\FoodLink---Smart-Food-Donation-Rescue-App
git pull
flutter pub get
flutter analyze
flutter test
cd functions
npm install
npm test
cd ..\tests\rules
npm install
java -version
node --version
npm install -g firebase-tools
firebase --version
firebase emulators:exec --only firestore,storage --project demo-foodlink "npm test"
```

Expected: analyze 125 info / 0 errors / 0 warnings (Windows SDK may
differ slightly); Flutter tests all pass (569 at Phase 10);
Functions 32/32; emulator suites all pass against the fake
`demo-foodlink` project only. Then one app launch against the real
project after the deployment steps below — register → provision →
re-login, NGO request → approve → confirm → collect with code →
deliver, image upload/display, push delivery on a real device.

## Owner deployment checklist (in order)

Dev first for every step; name the project explicitly on every
deploy (`.firebaserc` default is dev, but do not rely on it).
Repeat for prod only after dev verification passes.

1. Windows verification above; fix any emulator rule-syntax or
   access-limit failures first.
2. Backup decision; confirm Firestore/bucket locations against
   the provisional DEC-09 region (asia-south1) and that each
   project's Storage bucket exists.
3. Approve Blaze (DEC-05); set `OWNER_UID` secret per project;
   deploy Functions to dev
   (`firebase deploy --only functions --project
   foodlink-donor-app-dev-2026`); confirm Scheduler jobs enabled.
4. Deploy Firestore rules + indexes to dev
   (`firebase deploy --only firestore --project
   foodlink-donor-app-dev-2026`).
5. Backfill existing accounts' claims in dev
   (`functions/README.md`), **then** deploy Storage rules to dev
   (`firebase deploy --only storage --project
   foodlink-donor-app-dev-2026`). Never deploy storage rules
   as-is to a project before its backfill — pre-mirroring NGO
   accounts would lose photo reads (fail closed), and the
   null-field / download-token behaviours must be verified in
   dev first (`storage.md`).
6. Provision/verify Admins (owner-only, DEC-06); confirm full
   claims triple + active Admin doc before relying on Admin
   branches.
7. Live re-audit in dev: cross-user denials,
   registration→provisioning→re-login, NGO verification review,
   mid-session suspension, image lifecycle (incl. verified-NGO
   open/closed photo reads), expiry job, push end-to-end, plus
   the `security-audit.md` residuals. Then repeat steps 3–6 for
   prod (`foodlink-donor-app-2026`) and re-audit there.
8. Later/separate: App Check, iOS/APNs, pending decisions (§3),
   rules denying direct workflow writes once callable wiring is
   live-proven.
