# FoodLink — Phase 8 Security Rules and Authorization Audit

> **Superseded in part (2026-12-12 Spark scope decision).**
> FoodLink is a university semester project / academic demo on the
> free Spark plan: no Blaze, no Cloud Functions deployment, no
> Storage bucket, no custom claims. Where this document describes
> Blaze/Functions/claims/Storage as required or pending deployment,
> it is historical. Current design and status:
> `final-report.md` (READY FOR ACADEMIC DEMO SETUP).


Status: audit + in-repo fixes complete (2026-12-11), plus the
production-release code fixes below. **Nothing in this document
has been deployed.** Firestore rules, Storage rules and Cloud
Functions remain undeployed; Blaze billing is still a pending
owner decision (DEC-05), and the DEC-09 region is provisional
pending the Firestore/bucket location check (Node 22 +
TypeScript are decided — see the decision register). Production
guarantees therefore still depend on whatever rules currently
exist in the `foodlink-donor-app-2026` (prod) project, which
this phase did not inspect or change; dev is
`foodlink-donor-app-dev-2026`.

## Production-release update (code only, undeployed)

- **Storage 2-document limit — resolved in code, pending
  backfill + deploy.** Production Storage rules read at most 2
  unique Firestore documents per evaluation (emulator does not
  enforce). The verified-NGO photo read previously read `users`
  + `ngoProfiles` + `donations` (+ lock when closed) = 3–4 and
  was expected to deny in production. It now authorises from the
  mirrored claims triple (`role`/`accountStatus`/
  `verificationStatus`, DEC-10; documents remain the source of
  truth, every trusted writer re-mirrors the full object) and
  reads only `donations` (open, 1) or `donations` +
  `activePickupRequests` (closed with lock, 2). Owner/admin
  paths unchanged (≤2; admin keeps claim + trusted-document
  check). Full enumeration: `storage.md`. Existing accounts
  must be claims-backfilled per project before these rules
  deploy (`functions/README.md`); missing claims deny (fail
  closed).
- **Claims revocation lag — accepted residual.** Claims refresh
  on sign-in, roughly hourly, or on forced refresh, so a
  just-suspended/unverified NGO may keep **photo reads only**
  for up to ~1 hour. Firestore rules/Functions read the trusted
  documents, so requests, approvals, private data and writes
  stop immediately; admin reads have no lag. Pinned by an
  emulator test so any tightening is a deliberate change.
- Also fixed in code in the same release train (details in
  `final-report.md`): donor/unverified-NGO browse query scoping,
  device-token platform casing, `completeRegistration` +
  `syncEmailVerified` client wiring, `OWNER_UID` secret binding
  (`defineSecret` + `secrets: [...]`), Node 22 engines,
  `firestore.indexes.json` (single composite
  `donations(status, safeUseDeadline)`), `.firebaserc`
  (default alias = dev).
- Still deployment-blocked: Blaze approval, Functions/rules/
  indexes deployment (dev first), claims backfill, emulator
  suite on Windows, and dev-project verification of the two
  emulator divergences (null-field cross-service reads,
  download-token metadata denial — `storage.md`).

## Scope and method

Audited every authorization surface against the SRS v2.0 and the
decision register (DEC-03/04/05/06/10/12/18/19):

- Firebase Authentication session handling, fail-closed paths,
  error-message leaks, registration/provisioning, suspension.
- Every Firestore collection: `users`, `ngoProfiles`, `donations`,
  `pickupRequests`, `activePickupRequests`, `allocations`,
  `donationPrivate` (+ `approvedNgos` markers),
  `pickupRequestPrivate`, `pickupCodeAttempts`, `pickupEvents`,
  `notifications`, `distributionRecords`, `ngoVerifications`,
  `auditLogs`.
- Storage rules: path ownership, type/size (DEC-19), and read-model
  drift from `firestore.rules`.
- Role authorization and self-promotion, NGO verification, account
  suspension, donation/request ownership, donor approval, Admin
  monitoring-only boundary, guest access, demo access, data
  validation, trusted-field immutability, privilege escalation,
  duplicate requests, and race conditions (exclusive claim,
  allocation counters, pickup-code attempts).
- Cross-layer drift: Dart planner/repository/state checks vs
  `firestore.rules` vs `storage.rules` vs
  `functions/src/validation.ts`. Where layers disagreed, the
  strictest correct behaviour won.

Method: three independent read-only audits (Firestore rules;
Storage/Auth/profile/demo/guest; Dart repositories/state vs
rules/Functions), synthesized, then fixed in-repo with a regression
test per fix. Baseline at `9dc1151d`: 529 Flutter tests, analyzer
123 info / 0 errors / 0 warnings, Functions 15/15.

Verdict before fixes: **not safe to deploy the rules as they were.**
The trusted-field core was sound (no client self-promotion to
Admin or NGO-verified), but the workflow layer trusted
participants and admins far beyond the documented model.

## Findings

Severity: C = critical, H = high, M = medium, L = low.
Status: **Fixed** = fixed in this phase (code/rules/tests);
**Deployment** = blocked on rules/Functions deployment;
**Interim** = accepted interim boundary with reason.

| # | Sev | Surface | Finding | Status |
|---|-----|---------|---------|--------|
| 1 | C | `firestore.rules` donations | Workflow update trusted lock *existence* (incl. released locks) and included Admin: a released-lock NGO, the donor, or an Admin could rewrite counters/status standalone, reset allocated quantity after approval, fake completion/cancellation, poison moderation fields, clear image refs — defeating exclusive-claim arithmetic. | Fixed: workflow writes must name the single causing request (`lastWorkflowRequestId`) and match its exact counter delta; moderation fields move only in the moderation branch; image refs clear only on owner cancel. |
| 2 | C | `firestore.rules` pickupRequests | Update branches checked the status transition but not per-branch fields: an NGO could forge a donor-confirmed `handover` during confirm/no-show/dispute transitions and collect without the code; other branches could forge quantities/timestamps and hide private keys inside nested maps. | Fixed: per-branch affected-field allowlists, nested-map exact-key/type/cap validation, handover only via stored donor confirmation or matching pre-recorded code attempt. |
| 3 | H | pickupRequests terminal transitions | Terminal transitions did not require lock release, marker deactivation, allocation release or counter release; cancelling without marker deactivation retained exact address/contact indefinitely. Delivered marker/lock stayed active forever. | Fixed: terminal cleanup after-states required in rules and planner; delivery releases lock and deactivates marker. |
| 4 | H | `activePickupRequests` | Lock could be released while its request was still active, then a second concurrent request created; reactivation could point at an older request. | Fixed: release only when the named request is terminal after the batch; reactivation only for a request created in the same batch. |
| 5 | H | `allocations` | Participants could rewrite allocations at any state; approval accepted non-`active` allocation statuses; Admin could release anytime. | Fixed: create only during pending→approved with status `active`; updates only in the same batch as the matching request transition; reserved quantity immutable. |
| 6 | H | Role/suspension gates | Gates missing outside request creation/approval/browse: donation create required only sign-in (NGO/Admin/suspended/unprovisioned/anonymous could create); self-request/self-approval possible; suspended donor/NGO/Admin kept many paths; `isAdmin()` trusted the claim alone, so a suspended/demoted Admin kept access until token revocation. | Fixed: active trusted Donor only for donation create; self-request denied in state/planner/rules; `isAdmin()` requires claim **and** active Admin document in both rules files; participant branches recheck role/accountStatus; gate ends suspended sessions. |
| 7 | H | NGO eligibility rechecks | Eligibility not rechecked at confirm/collect/private-address read; released lock retained donation/photo read. | Fixed: rechecks in rules and planner; lock must be `active` everywhere it grants anything. |
| 8 | H | Pickup code | Attempts recordable at any request status; donor could rotate code/reset failed attempts anytime; Functions counted `pickupRequestPrivate.failedCodeAttempts` while direct-client attempts counted `pickupCodeAttempts` — cross-path extra guesses. | Fixed: attempts only while `scheduled`, +1 capped at 5; code/failed-count immutable after create; Functions use one attempt source of truth and clear code on collect. |
| 9 | H | `pickupEvents` / `notifications` | Events allowed `actorRole: "System"` impersonation, forged names/statuses/quantities, donation-only events naming an arbitrary NGO. Notifications allowed spam to Admin/any donor/lock NGOs; related donation not bound to related request. | Fixed: event-type enum, actor role must match trusted role and participation, System only for expiry types after deadline; notifications only between participants (or Admin/participant as documented), related donation must match the request. |
| 10 | H | Coordination | Either participant could schedule/change confirmed time unilaterally; confirmed/proposed times could be past or outside the pickup window; no-show reportable before confirmed time; client timestamps unbounded below; collect backdatable after deadline or while cancelled/under review/expired. | Fixed: propose/respond semantics (other party only), `validPickupInstant` (future −5 min, inside window, by deadline) in rules/planner/state/Functions, no-show only after confirmed time, client timestamps bounded to [now−7d, now+5m]. |
| 11 | H | Validation | Omitted/deleted timestamps passed (defaults used `request.time`); `hasOnly` without required fields; profile/donation/request fields lacked types/caps/enums; `imageRefs` unbounded with foreign paths/URLs; declaration need not be true; dates/window unchecked; owner could delete fields or bait-and-switch quantity/unit/divisible/deadline; participant-cancel reason optional in rules. | Fixed: required-field + type/cap/enum validation in rules and Dart; `imageRefs` ≤5 and path-bound to the donation; declaration must be true; quantity/unit/divisible frozen once allocated; cancel/reject/refuse/expire reasons required ≤300. Residual: pending-request bait-and-switch cannot be fully expressed in rules (no query); approval rechecks terms. |
| 12 | H | `storage.rules` writes | Write required only signed-in owner UID path + DEC-19 type/size: no trusted Donor role, active status, donation existence/ownership/status; unlimited objects under arbitrary donation IDs; evidence overwritable/deletable during review/dispute/completion. | Fixed: active trusted Donor, own donation, draft/available for create/update, draft/available/cancelled for delete, extension must match content type, custom metadata and download tokens denied. |
| 13 | H | `storage.rules` reads | Reads trusted path segments, did not bind donation `donorUid` or `imageRefs`; `allow read` included `list`; orphan/removed objects remained readable/listable; released lock granted perpetual photo read. | Fixed: get bound to referenced image on the real donation; list owner/Admin only; NGO get only open listing or active lock. |
| 14 | H | Image display | `getDownloadURL()` minted non-expiring bearer-token URLs, contradicting docs claiming display-time rules kept applying; anyone with a URL could share it after cancellation/hiding/suspension/removal. | Fixed: authenticated byte download (`getData(5 MB)`) + `Image.memory`; no URL API remains in `lib/` (test-pinned); not-found/unauthorized errors collapsed. |
| 15 | H | Registration session | Registration granted a client-asserted role session before trusted provisioning; combined with permissive donation/Storage rules an unprovisioned account could persist real donations/photos in the first session. | Fixed: `provisioningPending` session with a setup screen and no dashboard; rules require trusted role documents regardless. |
| 16 | M | Mid-session suspension | Suspension/revocation not enforced by gate/refresh; cached profile and pending trusted-change overlay could mask server suspension. | Fixed: gate/refresh end suspended sessions; durable suspension wins over overlay; overlay reduced to enums and survives logout only as status/verification. |
| 17 | M | Non-divisible requests | Partial request of a non-divisible donation wasted the whole lot (approval allocated whole, reserved part). Functions already required whole-lot. | Fixed: whole-lot required in state/planner/rules. |
| 18 | M | Admin moderation | Rules exceeded Dart moderation: cancel/expire many statuses without deadline/reason/allocation guard; restore target forgeable; dispute-close could tamper fields. | Fixed: moderation branch narrowed to Dart preconditions (hide/restore/remove/expire with reasons and recorded pre-review status). |
| 19 | M | `distributionRecords` | Rewritable forever; update skipped caps; quantities need not match the request. | Fixed: create-only, exact match to delivered request, caps, integer beneficiary count. |
| 20 | M | Guest oracle | `resource == null` reads did not require sign-in: guests could distinguish missing vs existing private documents. | Fixed: all null-resource reads require sign-in. |
| 21 | M | Predictable IDs | `prefix-<millis>-<counter>` and `img-<microseconds>-<counter>` IDs plus the error oracle made enumeration easier. | Fixed: 128-bit `Random.secure` hex IDs for state records and images. |
| 22 | M | Privileged repository APIs | `addUser` / `updateTrustedFields` had no internal authorization; session-cache Admin could unlock UI in-process. | Fixed: active-Admin guard (NGO self-submission exception), input validation; created account still has no trusted role until owner provisioning. |
| 23 | M | Logout/cache retention | App session cleared before Firebase sign-out (failure left a restorable session); `_profiles` never cleared; donation cache merged rather than replaced — cross-user stale data on shared devices. | Fixed: sign-out first, error surfaces; caches cleared on sign-out/user change. |
| 24 | M | Image cleanup | Best-effort, unordered, non-retryable; removed refs deleted before uploads/final refs persisted; delete stopped at first failure. | Fixed: upload → persist refs → delete removed; delete attempts every ref and aggregates failure. Residual: cancel cleanup failure is surfaced via sync error, not retried automatically. |
| 25 | M | Image metadata | Storage trusted declared type; custom metadata/download tokens unrestricted; extension unconstrained; original bytes uploaded unstripped — EXIF/GPS could leak exact location. | Fixed: extension/type binding, metadata/token denial in rules, JPEG APP1 and PNG eXIf stripping before upload. Residual: magic-prefix sniffing only; no full decode/re-encode. |
| 26 | H | Functions `requireAdmin` | Accepted claim **or** role doc; ignored suspended/disabled/mismatch/revocation. | Fixed in source/tests; **Deployment** for effect. |
| 27 | H | Functions `setAccountStatus` | Invalid status coerced to `active` for validation then written raw; target/Admin-count checks outside transaction (races). | Fixed in source/tests; **Deployment**. |
| 28 | M | Functions registration/review/provisioning | `completeRegistration` could reactivate a pre-suspended account, reset NGO verification, overwrite `createdAt`, lacked caps; `reviewNGOVerification` did not verify target role; `provisionAdmin` validation/atomicity gaps. | Fixed in source/tests; **Deployment**. |
| 29 | M | Functions `expireDonations` | No status filter/order: starvation on old terminal docs, >500-write transaction failure. | Fixed in source/tests; **Deployment**. |
| 30 | L | Documentation drift | Admin-provisioning doc claimed in-app `createAdminAccount` existed; rules docs overstated guarantees; delivered-marker/legacy-counter behaviour inconsistent. | Fixed: docs updated this phase. |
| 31 | — | Direct client writes | Workflow writes go client→Firestore under rules instead of callable Functions (Phases 4–7 deviation, recorded). | **Interim**: rules now bind every workflow write to its causing transition; callable Functions remain the target after Blaze/DEC-09. |
| 32 | — | Admin claim branches | Admin rule branches require the mirrored custom claim and stay closed until Functions deploy. | **Interim** (fail closed). Note Phase 8 also requires the active Admin document, so a stale claim alone never suffices. |
| 33 | — | Approval-time email | Another user's Auth `email_verified` is not readable in rules; trusted document mirror is interim, Functions authoritative. | **Interim** / **Deployment**. |
| 34 | — | Image count | The ≤5-per-donation count cannot be expressed in Storage rules. | **Interim**: app/repository enforced; rules bound refs to ≤5 on the donation document. |
| 35 | — | Scheduled expiry | Client-triggered only until Functions deploy. | **Deployment**. |
| 36 | — | Free-text content | Event/notification text cannot be proven free of private data by rules. | **Interim**: private keys banned, lengths capped; clients must never embed address/code/contact. |
| 37 | — | Counter derivation | Rules cannot sum all allocations; exact per-transition deltas are checked instead. | **Interim** / **Deployment** (Functions derive fully). |
| 38 | — | Re-login after registration | Newly registered users cannot sign back in after logout until trusted provisioning runs. | **Deployment** (owner provisioning or Functions). |
| 39 | — | Rules access-call limits | Complex batches may exceed Firestore document-access-call limits. | **Deployment** verification: emulator tests exercise full legitimate batches on Windows; not run in this VM. |

Areas verified sound and preserved: no client self-promotion
(`role`, `accountStatus`, `emailVerified`, NGO
`verificationStatus` never client-writable); `ngoVerifications`
and `auditLogs` deny client writes; deny-by-default catch-alls;
every collection denies delete; NGO can never read the pickup
code; private-address marker activation is donor-bound; identity
fields immutable; events append-only; notification update is
`readAt`-only; guest surface static; no production demo surface;
login/reset errors non-enumerating; Admin monitoring-only.

## What is proven, static-only, deployment-blocked

- **Proven in this VM:** Dart planner/repository/state denial and
  allowed paths, auth/gate behaviour, image-store behaviour, and
  Functions handler logic — by the Flutter and `node:test` suites
  (fakes/seams only; no real Firebase writes).
- **Static-only:** `firestore.rules` / `storage.rules` shape —
  pinned by static invariant tests. Static tests do **not** prove
  the rules engine enforces anything.
- **Not run:** Firebase Emulator Suite rules tests
  (`tests/rules/`) — written this phase, syntax-checked, but the
  VM has no Firebase CLI or Java. They must run on Windows before
  any rules deployment. Rule syntax, forward function references
  and document-access-call limits are therefore **unverified**.
- **Deployment-blocked:** everything in rows 26–29 and 33–39
  above, plus the rules themselves: until the owner deploys them,
  production is governed by whatever rules the live project
  already has.

## Owner deployment checklist (in order)

1. On Windows: `flutter pub get`, `flutter analyze`,
   `flutter test`; `npm test` in `functions/`; run the emulator
   rules tests (`tests/rules/README.md`) against a demo project.
   Fix any rule-syntax or access-limit failures before deploying.
2. Environments are named: prod `foodlink-donor-app-2026`, dev
   `foodlink-donor-app-dev-2026` (`.firebaserc` default = dev).
   Take a Firestore backup / decide the backup approach
   (DEC-05 remnant), and confirm Firestore/bucket locations
   against the provisional DEC-09 region (us-central1).
3. Deploy to **dev first**, naming the project explicitly:
   Firestore rules + indexes
   (`firebase deploy --only firestore --project
   foodlink-donor-app-dev-2026`).
4. Backfill existing accounts' claims in dev
   (`functions/README.md`), confirm the bucket, then deploy
   Storage rules to dev and verify the null-field and
   download-token behaviours there (`storage.md`). Do not deploy
   storage rules as-is to any project before its backfill.
   Repeat rules/indexes/backfill/storage for prod only after dev
   verification.
5. Approve Blaze (DEC-05), set the `OWNER_UID` secret per
   project, deploy Functions (Node 22) to dev, verify, then
   prod: `firebase deploy --only functions --project <project>`.
6. Provision/verify Admin accounts (owner-only, DEC-06) and
   confirm full custom-claim mirroring
   (`{role, accountStatus, verificationStatus}` + active Admin
   document both present) before relying on Admin branches.
7. Re-audit after deployment: cross-user denial checks against
   the real project, registration → provisioning → re-login,
   NGO verification review, suspension taking effect mid-session,
   image upload/display/cleanup, expiry job, and the emulator
   matrix re-run against deployed rule versions.
8. Phase 9 (FCM) and App Check remain separate, later work.

## Residual risks accepted for now

- Pending-request listing bait-and-switch (row 11), free-text
  private data (row 36), image content sniffing depth (row 25),
  cancel image-cleanup retry (row 24), and general issue reports
  with no related donation/request remaining session-only
  (no durable collection yet) are documented, not silently
  accepted as solved.
- Claims revocation lag on NGO photo reads (up to ~1h, bounded
  to photos; see the production-release update above) is an
  accepted residual of the 2-document-limit fix. The 2-document
  defect itself is resolved in code only — it stays a live risk
  until claims backfill + rules deployment + dev verification
  complete, in that order.
