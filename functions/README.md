# FoodLink Cloud Functions — OPTIONAL Blaze path (not deployed)

> **Not required for the academic demo.** Owner scope decision
> 2026-12-12: FoodLink is a university semester project on the free
> Spark plan — no Blaze billing and no Cloud Functions deployment.
> Registration, Admin provisioning, NGO verification/suspension,
> expiry, photos and notifications are implemented client-side
> under Firestore rules (see `docs/firebase/final-report.md`).
> This directory is kept as a documented future option only.
>
> What deploying it would add, if the owner ever explicitly
> approves Blaze: server-written trusted fields and custom-claims
> mirroring, callable pickup workflow with full counter derivation,
> scheduled expiry (`expireDonations`), FCM push sending
> (`sendPushForNotification`), Auth-user disable on suspension,
> server-written audit entries, and Admin provisioning via
> `provisionAdmin`. None of that is needed for, or part of, the
> Spark demo. Do not deploy from this repo without that decision.

# FoodLink Cloud Functions (Phases 4 + 6 + 9) — original design

Trusted server logic for FoodLink: the **only** writers of the
trusted fields (`users/{uid}.role`, `accountStatus`,
`emailVerified`, `ngoProfiles/{uid}.verificationStatus`). Clients
can never write those fields — `firestore.rules` denies it and the
app has no API for it.

## Functions

| Function | Type | Who can call | What it does |
|---|---|---|---|
| `completeRegistration` | callable | the signed-in user, for themselves | Claims Donor/NGO at registration: creates `users/{uid}` (+ `ngoProfiles/{uid}` for NGOs) with the server-set role and mirrors the full claims object. Refuses Admin and any second role (`already-exists`). Request `{role: 'donor'\|'ngo', displayName, phone, donorType}` → `{uid, role: 'Donor'\|'NGO', accountStatus}`. |
| `syncEmailVerified` | callable | the signed-in user, for themselves | Refreshes `users/{uid}.emailVerified` (+ `updatedAt`) from the caller's Auth record. Request `{}` — UID from the token, value from Auth; no payload field is read or trusted. → `{uid, emailVerified}`; `unauthenticated` signed out, `not-found` when no profile document exists yet. |
| `reviewNGOVerification` | callable | Admin (claim or role document) | Decides an NGO verification (pending → verified/rejected, verified → suspended, suspended → verified), writes the decision record + audit entry, re-mirrors full claims. |
| `setAccountStatus` | callable | Admin | Suspends/reactivates an account: same guards as the app (reason required, no self-suspension, never the only active admin). Suspension disables the Auth user and revokes refresh tokens. Re-mirrors full claims (also on the idempotent-repair path). |
| `provisionAdmin` | callable | project owner only (`OWNER_UID` secret, bound via `defineSecret` + `secrets: [...]`) | Creates or promotes an administrator account; already an active Admin → idempotent (`alreadyAdmin: true`, claims re-mirrored, no duplicate audit). |
| `submitPickupRequest` | callable | verified-email, verified, active NGO | Creates a `pending` request (holds no quantity) + active lock; notifies the donor. |
| `decidePickupRequest` | callable | the donation's donor | Approve (re-checks NGO eligibility + allocation) or reject with reason. |
| `confirmPickup` | callable | the donation's donor | Schedules an approved/no-show pickup; issues the one-time code + private instructions. |
| `cancelPickupRequest` | callable | requesting NGO (pending) or either participant | Withdraw/cancel per DEC-04; releases allocation + lock. Admins cannot call it successfully. |
| `confirmHandover` | callable | the donation's donor | Records a donor-confirmed handover (DEC-03 fallback) with a reason on a scheduled pickup. |
| `confirmCollection` | callable | the pickup's NGO | Confirms collection quantity with the pickup code, or after a recorded donor-confirmed handover; wrong codes count toward the 5-attempt lock. |
| `refuseCollection` | callable | the pickup's NGO | Refuses unsafe food at a scheduled pickup (FR-49); allocation → `refused`, quantity stays allocated. |
| `recordDistribution` | callable | the pickup's NGO | Records distribution; request → `delivered`, donation may → `completed`. |
| `expireDonations` | **scheduled** (`onSchedule`, every 15 min) | system | DEC-04 expiry sweep past the safe-use deadline. Not callable. |
| `sendPushForNotification` | **Firestore trigger** (`notifications/{id}` created) | system | Phase 9 trusted push delivery: idempotent `pushDeliveries` claim, recipients resolved from trusted docs, FCM multicast to `deviceTokens`, invalid tokens pruned. No client send path. See `docs/firebase/notifications.md`. |
| `cleanupDeviceToken` | **Firestore trigger** (`deviceTokens/{id}` created) | system | Deletes every other document holding the same token, so a device only receives the current user's pushes. |
| `pruneDeviceTokens` | **scheduled** (weekly) | system | Deletes device tokens untouched for 270 days. |

The pure rules (role parsing, transition tables, status guards,
owner check, claims construction, pickup eligibility/allocation/
collection/distribution/cancel/expiry) live in
`src/validation.ts` — dependency-free, unit tested with
`npm test`. The handler wiring in `src/index.ts` (callable
plumbing, Admin SDK calls, transactions) is reviewed by reading
and exercised end-to-end after deployment (below). No emulator
run is claimed.

## Custom claims mirror (DEC-10)

Documents are the source of truth; custom claims are a
read-optimised copy so `storage.rules` can authorise from the
token alone instead of reading `users/{uid}` +
`ngoProfiles/{uid}` (over the production cross-service
document-read limit). **Every** trusted writer that changes role,
account status or verification — `completeRegistration`,
`reviewNGOVerification`, `setAccountStatus`, `provisionAdmin`
(the only such writers; `syncEmailVerified` changes none of
them) — re-mirrors the **full** object after its transaction
commits, computed fresh from the source documents
(`mirrorCustomClaims` in `src/index.ts`, `buildCustomClaims` in
`src/validation.ts`). `setCustomUserClaims` overwrites the whole
object, so no partial `{role}`-only write exists anywhere: a
suspension cannot drop role/verification, an NGO approval cannot
drop role/accountStatus.

Exact claim keys/values (identical to the document values, all
three keys written every time):

- `role`: `"Donor"` | `"NGO"` | `"Admin"`
- `accountStatus`: `"active"` | `"suspended"`
- `verificationStatus`: NGOs — `"notSubmitted"` | `"pending"` |
  `"verified"` | `"rejected"` | `"suspended"` (missing/corrupt
  profile value mirrors as `"notSubmitted"`, which grants
  nothing); Donor/Admin — `null` (key present, value null, even
  if a stray `ngoProfiles` document exists).

A verified NGO in rules is exactly `role == "NGO" &&
accountStatus == "active" && verificationStatus == "verified"`
on `request.auth.token`. Claims reach the client on the next ID
token; after a change affecting the signed-in user the client
must force-refresh (`getIdToken(true)`) before claim-reading rule
checks pass. If a claims write fails after the document commit,
the document stays authoritative and the mirror is repaired by
repeating an idempotent writer (`setAccountStatus` same-state,
`provisionAdmin` already-admin) or by the backfill below.

### Backfill existing accounts' claims (owner script, not committed)

Accounts created before this mirror (role-only claims, or none)
need a one-time backfill per project. The script is **not**
committed and no credentials live in the repo; the owner runs it
locally with Application Default Credentials or a service-account
key kept outside the repo:

1. Target one project explicitly (`foodlink-donor-app-2026` prod
   or `foodlink-donor-app-dev-2026` dev — never both in one run);
   print the project ID and require a typed confirmation.
2. Page through `users` (e.g. 500/page, ordered by document ID).
   For each doc with a valid `role` (`Donor|NGO|Admin`) and
   `accountStatus` (`active|suspended`): read
   `ngoProfiles/{uid}` when `role == "NGO"`, build
   `{role, accountStatus, verificationStatus}` exactly as
   `buildCustomClaims` does (NGO verification value as stored,
   missing/corrupt → `"notSubmitted"`; non-NGO → `null`), and
   `setCustomUserClaims(uid, claims)`. Skip and log (UID only)
   docs with missing/corrupt role/status — never guess; fix the
   document through the audited paths first.
3. Support `--dry-run` first: log UID + the three claim values
   that would be written, write nothing. Review, then run for
   real. The backfill is idempotent — re-running writes the same
   values.
4. Verify: spot-check several accounts (Donor, pending NGO,
   verified NGO, suspended account, Admin) in the Console
   (Authentication → user → Custom claims) against their
   documents; confirm counts (scanned = written + skipped) and
   that every skip was explained. Users pick the new claims up
   on their next token refresh/sign-in.

## Phase 6 pickup functions — inputs / outputs

All callables require auth. Authority is read server-side from
`users/{uid}` / `ngoProfiles/{uid}` and Firebase Auth
`emailVerified` — never from client-supplied role/status fields.
Times are epoch milliseconds or ISO strings. Each handler runs
one Firestore transaction updating the request, donation
counters/status, `activePickupRequests` lock, `allocations`,
private markers, `pickupEvents`, `auditLogs` and `notifications`
atomically. Private address/instructions/code never appear in
events, notifications or audit metadata. Wrong-current-status
calls are refused (`failed-precondition`), which makes retries
of decide/confirm/cancel/collect/distribute safe.

Document shapes follow the Dart Phase 6 schema exactly
(`docs/firebase/pickup-requests.md`): request fields as the Dart
encoder writes them (`donorUid`/`ngoUid`, `reason` — not
`decisionReason` — nested `rescheduleProposal` / `noShowReport`
/ `collectionRejection` / `handover` maps, statuses
`pending|approved|scheduled|collected|delivered|rejected|
cancelled|expired|noShow|disputed`); handover is
`{method: "donorConfirmed"|"pickupCode", confirmedAt,
confirmedById, reason}`; allocation statuses are
`active|collected|delivered|released|refused`; donation
workflow fields are `status`, `allocatedQuantity`,
`reservedQuantity`, `collectedQuantity`, `remainingQuantity`,
`expiredAt`, `moderationReason`, `statusBeforeReview`,
`cancelledByAdmin`, `cancellationReason` (handlers preserve the
moderation/expiry fields they do not own). Counters:
**allocated** = committed active + refused (full lot for a
non-divisible donation once allocated), **reserved** =
uncollected active allocation quantity, **collected** =
recorded collected sum, **remaining** = total − allocated.
Refused quantity and collection shortfall stay allocated; they
are never re-offered. Event status fields store the Dart human
labels (`"Partially reserved"`, `"No-show"`, …), `""` when
absent. Direct notifications carry `recipientUid` with
`recipientRole: null`; admin notifications are one
role-addressed document (`recipientUid: null`,
`recipientRole: "Admin"`). Scheduled expiry events/
notifications/audit carry `actorRole: "System"`,
`actorName: "FoodLink"`, `actorUid: null` (no triggering user;
the client path instead writes the triggering user's uid,
which rules require, with the same System role/name).

- `submitPickupRequest({donationId, requestedQuantity,
  proposedPickupTime, message?, requestId? | idempotencyKey?})`
  → `{requestId, status:"pending", idempotent}`. A retry with
  the same `requestId`/`idempotencyKey` returns the existing
  request; a second active request by the same NGO for the same
  donation is `already-exists`. Email verification and NGO
  verification are separate gates; both are required, rechecked
  from trusted documents + Auth at submit and again at approval.
  Phase 6 donations must carry counters — no `totalQuantity`
  fallback for legacy documents.
- `decidePickupRequest({requestId, decision:"approve"|"reject",
  reason?})` → `{requestId, status, reservedQuantity?}`. Reason
  required to reject. Approval re-checks the NGO (verified email
  + verified + active) and allocation in the transaction:
  non-divisible allocates the whole lot exclusively (any
  existing allocated quantity, including a refusal, blocks);
  divisible allocated never exceeds the total; same NGO cannot
  hold two allocations. The approval batch creates
  `allocations/{requestId}` (`active`), moves counters, and
  activates the NGO's `approvedNgos` marker — the private
  address document itself is only created at confirm.
- `confirmPickup({requestId, confirmedPickupTime,
  pickupInstructions, exactAddress?, donorContact?})` →
  `{requestId, status:"scheduled"}`. Approved/no-show →
  scheduled, or a scheduled pickup's time/instructions update.
  Instructions are required (≤500 chars). Writes
  `donationPrivate/{donationId}` (exact address/instructions/
  contact; NGO-readable only while its marker is active) and
  the 6-digit code into `pickupRequestPrivate/{id}` only
  (donor/admin-readable in rules, **never the NGO**; not
  returned, notified, or logged). The code cannot change once
  created and failed attempts are not reset by a reschedule.
- `cancelPickupRequest({requestId, reason?})` → `{requestId,
  status:"cancelled"}`. Pending = NGO withdraw (reason
  optional); approved/scheduled/no-show = either participant,
  reason mandatory, strictly before the scheduled time (DEC-04).
  Releases the allocation (allocated + reserved drop), lock and
  marker. Disputed requests are resolved by admin decision, not
  here; admins cannot cancel through this path.
- `confirmHandover({requestId, reason})` → `{requestId,
  status:"scheduled"}`. Donor only, scheduled only, once,
  reason required; writes `handover: {method:"donorConfirmed",
  confirmedAt, confirmedById:<donorUid>, reason}`. The NGO
  cannot confirm its own handover.
- `confirmCollection({requestId, collectedQuantity,
  pickupCode?})` → `{requestId, status:"collected",
  collectedQuantity}`. NGO only. Either a valid donor-confirmed
  handover is already recorded (no code may be supplied), or
  the NGO presents the code, compared server-side against
  `pickupRequestPrivate`. Every entered code is recorded in
  `pickupCodeAttempts/{id}` (`attemptedCode`, `attemptCount`
  1–5; NGO-writable, participant/admin-readable in rules). A
  wrong code commits the incremented
  `failedCodeAttempts`/`attemptCount`, then refuses; at 5
  failures the code locks (even the correct code is refused)
  and only donor confirmation remains. On success the stored
  code is cleared (one-time), allocation → `collected`,
  counters keep the shortfall allocated, and lock/marker stay
  active while the allocation is held.
- `refuseCollection({requestId, reason, note?})` →
  `{requestId, status:"cancelled", donationStatus}`. NGO only,
  scheduled only; `reason` is a `CollectionRejectionReason`
  (`conditionMismatch|packagingConcern|temperatureStorage|
  other`; `other` needs a note). Writes `collectionRejection:
  {reason, recordedAt, note}`, collected quantity 0, allocation
  → `refused`; refused quantity stays allocated, a fully
  refused listing closes as `cancelled`. Donor + admins
  (role-addressed) notified.
- `recordDistribution({requestId, distributedQuantity,
  beneficiaryCount?, distributionNote?, distributionException?,
  remainingAfterDistribution?})` → `{requestId,
  status:"delivered", donationStatus}`. Distributed ≤
  collected; a shortfall needs a `distributionException`
  (`retained|spoiled|rejected|disposed|other`; `other` needs a
  note). Allocation → `delivered`; writes
  `distributionRecords/{id}` (`quantityDistributed`,
  `quantityRemaining`, `beneficiaryCount`, `distributionAt`,
  `exceptionReason`, `note`). Donation → `completed` only when
  nothing remains requestable/reserved (or expiry closed
  collection) and every non-released allocation is delivered
  or refused.
- `expireDonations` (scheduled) — donations past
  `safeUseDeadline` (max 100/run, `expiredAt` not yet set)
  expire in per-donation transactions: pending/approved/
  scheduled/no-show requests → `expired` with the Dart expiry
  reasons, active allocations released (allocated + reserved
  drop), locks/markers deactivated, donor + NGOs notified,
  admins role-notified only when approved pickups closed,
  audit/event history kept. Collected work continues to
  distribution; disputed stays disputed; the donation becomes
  `expired`, or `collected`/`completed` when part was already
  collected. Idempotent on re-run.

### What holds today (client + rules) vs after deployment

Nothing in Phase 6 is deployed yet — neither these Functions
nor the Phase 6 `firestore.rules` (rules deploy is owner-only,
after the emulator checklist in `docs/firebase/
firestore-rules.md`). In the repository today, the Dart client
(planner + state layer) and `firestore.rules` together already
encode: participant/admin reads, NGO eligibility from trusted
documents, anti-spoofing of ids, the duplicate lock, counter
arithmetic and the exact approval delta, legal transitions,
private/code separation (`pickupRequestPrivate` donor/admin
only, never the NGO; `pickupCodeAttempts` NGO-writable,
participant/admin-readable), append-only events, and admin
monitoring-only. Those guarantees hold in production only once
the owner deploys the rules.

What waits for Functions deployment (Blaze + DEC-09, below)
**plus** client callable wiring **plus** rules denying direct
client writes to the workflow collections: the NGO's Auth
`email_verified` re-check at approval (rules can only check
trusted documents / the `users.emailVerified` mirror — Auth is
authoritative), full counter/status derivation by summing all
allocations, free-text content validation (event/notification
text must not embed private data), scheduled expiry, claim
mirroring (DEC-10), server audit logging and FCM fan-out.
Until all three land, those are documented gaps in
client-direct enforcement — not silently assumed safe — and
the callables above enforce nothing in production.

### Rules the deploy must pair with (owned by the rules slice)

- `pickupRequestPrivate/{id}` contains the code **and**
  instructions: donor/admin read only, never the NGO. The
  NGO's private-details route is `donationPrivate/{donationId}`
  gated by its `approvedNgos/{ngoUid}` marker (`active:true`).
- `pickupCodeAttempts/{id}`: NGO-writable (its own guesses,
  count 1–5, +1 per attempt), participant/admin-readable. The
  collect comparison happens server-side (rules today,
  Functions after deployment), so the code is never exposed to
  the NGO client; handler events/notifications/audit carry
  attempt counts only, never the code.
- Once the client calls the callables, clients must not write
  `pickupRequests`, `allocations`, `activePickupRequests`,
  counters/status on `donations`, `pickupEvents`, `auditLogs`,
  `notifications` or `distributionRecords` directly.

## Status: source only — NOT deployed, NOT required (Spark demo)

Deploying would need **Blaze billing** and a future explicit owner
decision reversing the 2026-12-12 Spark scope. The sections below
are the historical deployment procedure for that optional path;
they are not demo setup steps. Demo setup is
`docs/firebase/final-report.md` §4.

## Before deploying (owner)

1. **Runtime: Node 22** (`engines.node: "22"` in `package.json` —
   the locked firebase-admin 14.6.0 requires >= 22 and the Node 20
   runtime is decommissioned; firebase-functions 7.4.0 supports
   it). **Region: provisional asia-south1**, centralised in the
   single `setGlobalOptions({ region: "asia-south1" })` call in
   `src/index.ts` (the client provisioner defaults to it). Before
   the production deploy, confirm the Firestore database and
   Storage bucket locations in the Console (DEC-09); if they are
   not asia-south1, change that one line **and** construct the
   client provisioner with the same region, or every callable
   fails `unavailable`/`not-found`. TypeScript is the scaffold
   language; the rules in `src/validation.ts` do not change with
   runtime/region.
2. **Environments** (DEC-05): academic demo project
   `foodlink-donor-app-2026`, development project
   `foodlink-donor-app-dev-2026`. Deploy to dev first
   (`firebase deploy --only functions --project
   foodlink-donor-app-dev-2026`), verify, then prod with the same
   command naming the prod project explicitly — never rely on a
   default project alias.
3. **Set the owner secret** for `provisionAdmin` (name only here;
   never commit the value), once **per project**:
   ```powershell
   firebase functions:secrets:set OWNER_UID --project foodlink-donor-app-dev-2026
   firebase functions:secrets:set OWNER_UID --project foodlink-donor-app-2026
   # paste that project's owner Firebase Auth UID when prompted
   ```
   Find the UID in the Firebase console (Authentication → Users →
   the owner's account → User UID; UIDs differ per project). The
   code binds it with `defineSecret("OWNER_UID")` +
   `secrets: [ownerUidSecret]` on `provisionAdmin` — 2nd gen
   requires both the set **and** the binding; either alone leaves
   `provisionAdmin` refusing every call
   (`failed-precondition`).
4. **Enable Blaze** on the target project (console → Upgrade),
   only with the owner's explicit approval. Phase 6 also needs
   **Cloud Scheduler** (created automatically for
   `expireDonations` on deploy under Blaze) — confirm the
   scheduler job exists and is enabled after deploying.
5. **Phase 6 additions:** deploy the paired `firestore.rules`
   (private-doc reads and no direct client workflow writes, see
   above) in the same release as the functions; confirm the
   client calls the callables instead of writing workflow
   collections directly. Queries used are single-field
   (`donationId`, `safeUseDeadline`, `role`), so no composite
   indexes are expected — if Firestore reports a missing index
   at runtime, create exactly the one it links to.

## Deploy (owner, after the steps above)

```powershell
cd functions
npm install
npm test        # unit tests for the trusted rules (no live project needed)
npm run build   # tsc — must be clean
firebase deploy --only functions
```

Also deploy the rules the Functions rely on (from the repo root):

```powershell
firebase deploy --only firestore:rules
```

## Verify after deploy (owner, Windows)

1. Register a Donor in the app → the app calls
   `completeRegistration` → check in the console that
   `users/{uid}` has `role: Donor` and the custom claims are the
   full triple `{role: "Donor", accountStatus: "active",
   verificationStatus: null}` (Authentication → user → Custom
   claims).
2. Register an NGO → `ngoProfiles/{uid}` exists with
   `verificationStatus: notSubmitted` and claims
   `{role: "NGO", accountStatus: "active",
   verificationStatus: "notSubmitted"}`.
3. Sign in as the provisioned Admin → approve the NGO in the app
   (or call `reviewNGOVerification`) → `ngoProfiles/{uid}` shows
   `verified` and the NGO's claims show `verificationStatus:
   "verified"` with role/accountStatus intact.
4. Suspend the NGO (`setAccountStatus`) → the NGO's next sign-in
   fails with "This account is suspended.", its Auth user shows
   Disabled, and its claims show `accountStatus: "suspended"`
   with role/verificationStatus intact. Reactivate → claims back
   to the verified triple.
5. Call `completeRegistration` a second time for the same account
   → `already-exists`. Call it with `role: "admin"` →
   `invalid-argument`. Call `provisionAdmin` as a non-owner →
   `permission-denied`; as the owner for an existing active Admin
   → `alreadyAdmin: true` and no new `auditLogs` entry. Verify an
   email, sign in again → `users/{uid}.emailVerified` matches
   Auth (via `syncEmailVerified`); call it signed out →
   `unauthenticated`.
6. Phase 6: as a verified NGO submit a request twice with the
   same `idempotencyKey` → one request, second call
   `idempotent:true`; submit again with a new key →
   `already-exists`. Approve as the donor, `confirmPickup`, then
   `confirmCollection` with a wrong code 5 times → code locked;
   correct code still refused; `confirmHandover` as the donor,
   then collection without a code succeeds.
   Check no code/address appears in `pickupEvents`,
   `notifications` or `auditLogs`, and that the NGO cannot read
   `pickupRequestPrivate`.
7. Phase 6 expiry: create a donation whose deadline passes,
   wait for the schedule (≤15 min), confirm donation/requests
   are `expired`, allocations `released`, and donor/NGO/admin
   notifications exist. Check the Cloud Scheduler job's last
   run in the console.

## Local testing

- `npm test` — the rule unit tests (no emulator, no credentials).
- Emulator (needs the Firebase CLI + Java on the machine):
  ```powershell
  firebase emulators:start --only functions,firestore,auth
  ```
  The handler wiring can then be exercised against the emulators;
  the VM used for this phase has neither the CLI nor Java, so no
  emulator run is claimed here.

## Files

- `src/index.ts` — the Phase 4 handlers + Phase 6 pickup workflow.
- `src/validation.ts` — the pure, tested rules.
- `test/validation.test.ts` — the rule tests (`node:test`).
- `package.json` — `firebase-functions ^7.4.0`,
  `firebase-admin ^14.6.0`, TypeScript, Node 22 engines.
