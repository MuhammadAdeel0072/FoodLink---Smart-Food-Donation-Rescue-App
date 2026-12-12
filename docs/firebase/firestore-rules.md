# FoodLink — Firestore Security Rules (Phases 4–9)

> **Superseded in part (2026-12-12 Spark scope decision).**
> FoodLink is a university semester project / academic demo on the
> free Spark plan: no Blaze, no Cloud Functions deployment, no
> Storage bucket, no custom claims. Where this document describes
> Blaze/Functions/claims/Storage as required or pending deployment,
> it is historical. Current design and status:
> `final-report.md` (READY FOR ACADEMIC DEMO SETUP).


Source of truth: `firestore.rules` in the repo root. Deploy (owner
only, after review):

```powershell
firebase deploy --only firestore:rules
```

Never edit the rules in the console without copying the change
back here. The rules (hardened in the Phase 8 audit,
`security-audit.md`; Phase 9 adds `deviceTokens`/`pushDeliveries`)
are **written, not deployed** — see `final-report.md` for the
deployment checklist and blockers.

## What the rules enforce

- **Deny by default.** Every collection not listed in the file is
  closed until its phase writes rules for it with tests. The
  catch-all `match /{document=**}` denies read/write.
- **`users/{uid}`**: the owner reads their own document; an admin
  reads any. Create: the owner only, client-owned fields only
  (`displayName`, `phone`, `email`, `donorType`), and the email
  must match the authenticated user's email. Update: the owner
  only, client-owned fields only. No client can write `role`,
  `accountStatus` or `emailVerified`. Delete: never.
- **`appConfig/donorTypes`** (Phase 3, `app-config.md`): the only
  publicly readable document — `get` on that docId only (Donor
  registration is pre-auth; the category list is not sensitive),
  `list` and every other `appConfig` document denied. Create/
  update/delete: active, email-verified Admin only, with exact
  shape validation (`categories` ≤30 entries of
  `{name 1–50, active bool, sortOrder 0–1000}`, server
  `updatedAt`, `updatedBy == auth.uid`). `users/{uid}.donorType`
  is a bounded string (Donor 1–50 — configured category or "Other"
  free text; NGO/Admin `''`), no longer an enum.
- **`ngoProfiles/{uid}`**: the owner NGO and admins read; the
  owning NGO creates/updates client-owned organisation fields
  only. No client can write `verificationStatus`. Delete: never.
- **`ngoVerifications/{id}`**: the owning NGO and admins read; no
  client writes at all (server-only).
- **`auditLogs/{id}`**: admins read; no client writes at all.
- **`donations/{id}`** (Phases 5–6): the owner donor and admins
  read; a verified, active NGO (trusted `users/{uid}.role` +
  `accountStatus` + `ngoProfiles/{uid}.verificationStatus`) reads
  open listings (`available`, `partiallyReserved`,
  `partiallyCollected`) for browsing, and a verified NGO whose
  `activePickupRequests/{donationId}_{uid}` lock exists keeps
  reading after the listing leaves the open states. Guests and
  unverified NGOs read nothing. Create: a donor only as
  themselves, client keys only, starting `draft` or `available`,
  counters initialised (`allocatedQuantity`, `reservedQuantity`,
  `collectedQuantity` = 0, `remainingQuantity` = `totalQuantity`),
  moderation fields empty, server timestamps. Owner content
  update: edit a draft/available listing, publish a draft, or
  cancel it — counters and workflow fields cannot change there.
  Workflow update (donor owner or NGO participant with a lock):
  only `status`, the four counters, `expiredAt`,
  `moderationReason`, `statusBeforeReview`, `cancelledByAdmin`,
  `cancellationReason`, `updatedAt` may change, with counter
  arithmetic (`remaining = total − allocated`,
  `0 ≤ reserved ≤ allocated ≤ total`,
  `0 ≤ collected ≤ allocated`), a legal DEC-12 status transition,
  and server `updatedAt`; participants cannot set `underReview`
  or `cancelledByAdmin`. Admin update: moderation only (hide to
  `underReview`, restore to `statusBeforeReview`, cancel, expire)
  — no content edits, no counter changes, no approve/collect.
  Delete: never. The document holds only the general pickup area;
  no exact address, instructions or donor contact field exists.
- **`pickupRequests/{id}`** (Phase 6): read by the donor, the NGO
  and admins only. Create: an eligible NGO only (trusted role
  `NGO` + `accountStatus` active + `verificationStatus` verified
  + its own Auth `email_verified`), as itself, for a real open
  donation, `donorUid` copied exactly from the donation,
  `0 < requestedQuantity ≤ remainingQuantity`, proposed pickup by
  the safe-use deadline, starting `pending` with empty workflow
  fields, and its `activePickupRequests` lock active for this
  request in the same batch. Phase 6 donations must carry
  `remainingQuantity`; there is deliberately no `totalQuantity`
  fallback (it would overstate a partly allocated listing), so a
  legacy Phase 5 document needs its counters initialised before
  it can take requests. Update branches: donor approve
  (`pending → approved`, NGO still eligible per trusted docs,
  donation open and in date, same-batch allocation and exact
  counter delta), donor reject, NGO withdraw, participant cancel
  with reason, NGO refuse with `collectionRejection`, confirm
  pickup time (`approved`/`noShow → scheduled`), same-status
  reschedule/coordination (only the donor writes `handover`),
  no-show report, NGO collect (`scheduled → collected`, only with
  donor handover confirmation already present or a matching
  pickup-code guess within 5 attempts), NGO deliver
  (`collected → delivered`, quantities reconcile, remainder needs
  an exception or note), participant dispute open (recording
  `statusBeforeDispute`), admin dispute close (restore or
  cancel; Admin also closes pending requests on listing removal
  and expires requests — never approve/reject/collect/deliver),
  participant
  expiry after the deadline. Identity fields
  (`donationId`, `donorUid`, `ngoUid`, `requestedQuantity`,
  `unit`, `createdAt`, names/contact) are immutable. Delete:
  never. The document has no `pickupInstructions`/`pickupCode`
  keys (hasOnly key list).
- **`activePickupRequests/{donationId}_{ngoUid}`**: duplicate
  lock. Read donor/NGO/admin. Created active by the NGO in the
  same batch as its pending request; released by a participant
  (or admin, release only) with `requestId` unchanged; a released
  lock reactivates only for a new request written in the same
  batch. An active lock's `requestId` can never be swapped.
  Delete: never.
- **`allocations/{requestId}`**: read donor/NGO/admin. Created by
  the donor in the approval batch (`reservedQuantity` =
  `requestedQuantity`, `collectedQuantity` = 0, request
  approved/scheduled after the batch). Participants update
  quantities/status within the requested amount
  (`0 ≤ collected ≤ reserved ≤ requested`); admins may only
  release/cancel with quantities unchanged. Delete: never.
- **`donationPrivate/{donationId}`**: exact address, pickup
  instructions, donor contact. Read by the donor, admins, and an
  NGO only while `approvedNgos/{ngoUid}` exists with
  `active == true`. Create/update by the donor owner only
  (`donorUid` must equal the donation's donor), length-capped.
  Delete: never.
  - **`approvedNgos/{ngoUid}`** marker: read by the donor, that
    NGO and admins. Only the donor activates it, and only when
    `getAfter(pickupRequests/{requestId})` shows that donor/NGO/
    donation with an allocation-holding status. Deactivation
    (`active == false`) on a terminal request transition
    (`cancelled`/`rejected`/`expired`/`delivered`) may be done by
    the donor, the NGO or an admin. Delete: never.
- **`pickupRequestPrivate/{requestId}`**: the 6-digit pickup code
  and per-request instructions. Read by the donor and admins
  **only — never the NGO**. Donor create/update only, code must
  match `^[0-9]{6}$`, `failedCodeAttempts` 0–5. Delete: never.
- **`pickupCodeAttempts/{requestId}`**: the NGO's code guesses.
  Read donor/NGO/admin. NGO create/update only for its own
  request; `attemptCount` starts at 1, increments by exactly 1,
  capped at 5, so the collect rule's server-side comparison is
  not an unlimited guessing oracle. Delete: never.
- **`pickupEvents/{id}`**: append-only history. Read
  donor/NGO/admin. Create: `actorUid` is the caller, ids match
  the real request (or donation for donation-only events), actor
  is a participant or admin, `eventAt` is server time, no
  private keys. Update/delete: never.
- **`notifications/{id}`**: read by the recipient, or by an admin
  for `recipientRole == 'Admin'` notifications. Create:
  `actorUid` is the caller, recipient is a participant of the
  related request/donation or the Admin role, no private keys,
  `createdAt` server time, `readAt` null. Update: recipient (or
  admin for Admin-role) sets `readAt` only. Delete: never.
- **`distributionRecords/{requestId}`**: read donor/NGO/admin.
  NGO create/update only, request `delivered` after the batch,
  quantities non-negative and within the collected quantity.
  Delete: never.
- **Admin checks** read the mirrored custom claim
  (`request.auth.token.role == "Admin"`, DEC-10). Until the
  Functions that mirror the claim are deployed, no user carries
  it and the admin branches are closed — fail closed. Admin is
  monitoring/moderation only: no rule lets an admin approve or
  reject a request, collect, deliver, activate a lock/marker, or
  edit listing content.

## What the rules cannot express

Documented in the rules header and `pickup-requests.md`; Cloud
Functions source covers these after deployment (Blaze/DEC-09
blockers apply):

- **NGO email verification at approval.** The donor's token cannot
  read the NGO's Auth `email_verified`. The approve rule
  re-checks trusted `users`/`ngoProfiles` and, if present, the
  trusted `users.emailVerified` mirror; Auth is authoritative and
  only trusted logic can read another user's Auth record.
- **Full counter derivation.** Rules check counter arithmetic and
  the exact approval delta, but cannot sum over all
  `allocations/{requestId}` documents, so deriving the counters
  (and the exact donation status) from every allocation is
  Functions territory.
- **Free-text content.** Event `description`/`reason` and
  notification `title`/`body` are length-capped and private keys
  are forbidden, but rules cannot prove the text itself contains
  no address/code/contact. Clients must never embed private data;
  Functions validate content after deployment.

## How the rules are tested

True enforcement testing needs the Firebase Emulator Suite with
`@firebase/rules-unit-testing` (see the checklist below). That
cannot run in the Linux VM used for this phase (no Firebase CLI,
no Java), so no emulator run is claimed here. What exists instead:

- `test/firestore_rules_test.dart` — static invariants over the
  rules file itself: deny-by-default catch-all, no permissive
  grant, trusted field names never client-writable, Phase 6
  collections/eligibility/private-code separation/admin
  monitoring-only shape. It guards against an accidental
  permissive edit; it does **not** prove the rules engine
  enforces them.
- The client-side guards are tested for real in the repository
  tests (the app never sends a trusted field in a client write).

## Emulator checklist (owner, Windows)

Prerequisites: Firebase CLI + Java installed; the repo at the
Phase 6 commit.

```powershell
# From the repo root. Starts the Firestore emulator with the
# repo's rules; no real project is touched.
firebase emulators:start --only firestore
```

The emulator rules suites live in `tests/rules/` (170 cases;
see `tests/rules/README.md` for the exact Windows commands).
They are written and syntax-checked but have not been run yet
(no Firebase CLI/Java in the build VM). At minimum, prove each
of these against the emulator before the rules are deployed:

Phases 4–5:

1. Unauthenticated read of `users/{uid}` → denied.
2. A signed-in user reads their own `users/{uid}` → allowed;
   another user's → denied.
3. A signed-in user creates their own `users/{uid}` with only
   client fields → allowed; with a `role` key → denied.
4. A signed-in user updates their own `displayName` → allowed;
   updates `accountStatus` → denied.
5. An Admin (custom claim `role: "Admin"`) reads another user's
   document → allowed.
6. Any client write to `ngoVerifications/{id}` or `auditLogs/{id}`
   → denied.
7. Any read/write on an unlisted collection → denied.
8. A donor creates `donations/{id}` with their own `donorUid` and
   initialised counters → allowed; with another donor's UID, or
   non-zero `allocatedQuantity`, or `remainingQuantity` ≠
   `totalQuantity` → denied.
9. A donor updates their own available donation's content →
   allowed; another donor's → denied; changing `donorUid` or any
   counter via a content update → denied.
10. A verified active NGO reads an available donation → allowed;
    an unverified NGO or a guest → denied.

Phase 6:

11. An eligible NGO (verified, active, email-verified) creates a
    pending request + active lock in one batch → allowed. Each
    ineligible variant → denied: unverified NGO, suspended
    account, unverified email, quantity > `remainingQuantity`,
    proposed time after the deadline, donation not open, request
    without the lock in the batch.
12. Spoofing: request with another NGO's `ngoUid`, or a
    `donorUid` that does not match the donation → denied.
13. Duplicate lock: a second active request for the same
    donation+NGO (including swapping the active lock's
    `requestId`) → denied; after release, a new request +
    reactivated lock in one batch → allowed.
14. Cross-donor approve: a donor who does not own the donation
    approving its request → denied. Owner approve without the
    allocation, or with counters moved by the wrong amount →
    denied; with allocation + exact counter delta → allowed.
15. Exclusive vs divisible counters: approving the full remaining
    quantity leaves `remainingQuantity` 0 and a further request →
    denied; approving part of a divisible donation leaves the
    rest requestable; any update breaking
    `remaining = total − allocated` or the counter bounds →
    denied.
16. Private address: NGO reads `donationPrivate` before approval
    → denied; after approval with an active marker → allowed;
    after a terminal transition deactivates the marker → denied.
    A donor activating a marker for a pending/rejected request,
    or for another donor's donation → denied.
17. Pickup code: NGO reads `pickupRequestPrivate` → always
    denied. Code attempts: first attempt `attemptCount` 1 →
    allowed; jumping the count, a 6th attempt, or another NGO
    writing attempts → denied. Collect with a wrong code and no
    handover confirmation → denied; with the correct code within
    5 attempts → allowed; with donor handover confirmation →
    allowed. NGO writing its own `handover.donorConfirmed` →
    denied.
18. Events/notifications: participant creates an event/
    notification matching the real request → allowed; spoofed
    `actorUid`, mismatched ids, a `pickupCode`/
    `pickupInstructions` key, or updating/deleting an event →
    denied. Recipient marks a notification read → allowed;
    anyone else, or changing any other field → denied.
19. Admin monitoring-only: admin reads requests/allocations/
    events, moderates a listing, and closes a dispute (restore
    or cancel) → allowed. Admin approving/rejecting a request,
    collecting, delivering, editing listing content, changing
    counters, or activating a lock/marker → denied.
20. Workflow transitions: illegal jumps (e.g. `pending →
    collected`, `delivered → scheduled`, participant setting
    `underReview`) → denied; participant cancel without a reason
    → denied; deliver with quantities exceeding collected, or a
    remainder with no exception/note → denied.
