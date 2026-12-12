# FoodLink — Pickup Requests (Phase 6)

> **Superseded in part (2026-12-12 Spark scope decision).**
> FoodLink is a university semester project / academic demo on the
> free Spark plan: no Blaze, no Cloud Functions deployment, no
> Storage bucket, no custom claims. Where this document describes
> Blaze/Functions/claims/Storage as required or pending deployment,
> it is historical. Current design and status:
> `final-report.md` (READY FOR ACADEMIC DEMO SETUP).


Phase 6 persists the pickup workflow in Firestore: an eligible NGO
requests (part of) a donation, the donor approves, pickup is
coordinated and collected, and the NGO records distribution.
Statuses are DEC-12 (SRS §6.2 requests, §6.3 donations), kept
separate because a divisible donation can have several requests in
different states.

**Status: code, rules and Functions source only — nothing here is
deployed.** See "Deployment blockers" below.

## Collections

| Collection | Document | Contents / notes |
|---|---|---|
| `donations/{id}` | one listing | Adds Phase 6 counters `allocatedQuantity` (committed active + refused), `reservedQuantity` (uncollected active), `collectedQuantity` (recorded collected), `remainingQuantity` (`total − allocated`), plus `expiredAt`, `moderationReason`, `statusBeforeReview`, `cancelledByAdmin`. General pickup area only — never exact address/instructions/contact. |
| `pickupRequests/{id}` | one NGO request | `donationId`, `donorUid`, `ngoUid`, `donationName`, `ngoName`, `ngoContact`, `requestedQuantity`, `unit`, `proposedPickupTime`, `confirmedPickupTime`, `status`, `message`, `reason`, `collectedQuantity`, `collectedAt`, `deliveredAt`, `distributedQuantity`, `beneficiaryCount`, `distributionNote`, `rescheduleProposal`, `noShowReport`, `expiredAt`, `collectionRejection`, `remainingAfterDistribution`, `distributionException`, `statusBeforeDispute`, `handover`, `createdAt`, `updatedAt`. Never `pickupInstructions`/`pickupCode`. |
| `activePickupRequests/{donationId}_{ngoUid}` | duplicate lock | `donationId`, `donorUid`, `ngoUid`, `requestId`, `status` (`active`/`released`), timestamps. Deterministic id = at most one active request per donation+NGO. |
| `allocations/{requestId}` | committed quantity | `donationId`, `donorUid`, `ngoUid`, `reservedQuantity`, `collectedQuantity`, `status`, timestamps. Created by the donor in the approval batch. |
| `donationPrivate/{donationId}` | private listing data | `donorUid`, `exactAddress`, `pickupInstructions`, `donorContact`, timestamps. Subcollection `approvedNgos/{ngoUid}`: `requestId`, `active`, `approvedAt`, `updatedAt` — the marker that grants that NGO read access while active. |
| `pickupRequestPrivate/{requestId}` | pickup code | `donationId`, `donorUid`, `ngoUid`, `pickupCode` (6 digits), `failedCodeAttempts`, `pickupInstructions`, timestamps. Donor/admin read only — never the NGO. |
| `pickupCodeAttempts/{requestId}` | NGO code guesses | `donationId`, `donorUid`, `ngoUid`, `attemptedCode`, `attemptCount` (1–5, +1 per attempt), `updatedAt`. |
| `pickupEvents/{id}` | append-only history | `donationId`, `requestId`, `donorUid`, `ngoUid`, `actorUid`, `actorRole`, `actorName`, `eventType`, `description`, `fromStatus`/`toStatus` (donation), `requestFromStatus`/`requestToStatus`, `reason`, `quantity`, `eventAt`. No private keys. |
| `notifications/{id}` | in-app notification | `recipientUid`, `recipientRole`, `actorUid`, `type`, `title`, `body`, `relatedDonationId`, `relatedRequestId`, `createdAt`, `readAt`. No private keys. |
| `distributionRecords/{requestId}` | distribution record | `donationId`, `donorUid`, `ngoUid`, `quantityDistributed`, `quantityRemaining`, `beneficiaryCount`, `distributionAt`, `exceptionReason`, `note`, timestamps. |

Request statuses: `pending`, `approved`, `scheduled`, `collected`,
`delivered`, `rejected`, `cancelled`, `expired`, `noShow`,
`disputed`. Allocation-holding: approved, scheduled, collected,
delivered, noShow, disputed. Donation statuses: `draft`,
`available`, `partiallyReserved`, `reserved`, `partiallyCollected`,
`collected`, `completed`, `expired`, `cancelled`, `underReview`.

## Workflow

1. **Request.** An eligible NGO — trusted `users.role == 'NGO'`,
   `accountStatus == 'active'`, `ngoProfiles.verificationStatus ==
   'verified'`, and its own Auth email verified — creates a
   `pending` request and its active lock in one batch. Quantity
   must fit `remainingQuantity` (pending requests hold no quantity,
   BR-09) and the proposed time must be by the safe-use deadline.
   A legacy Phase 5 document without counters gains them in the
   same transaction as its first request (allocated/reserved/
   collected 0, remaining = total); the rules bound the requested
   quantity by both the pre-batch and post-batch remaining, so
   the counter write cannot inflate what is requestable.
2. **Decide.** The donor approves (NGO eligibility re-checked from
   trusted documents, donation open and in date; the same batch
   creates the `allocations/{requestId}` document, moves the
   donation counters (`reserved += requested`; `allocated +=
   requested` for a divisible listing, or to the full lot for a
   non-divisible one), and activates the NGO's `approvedNgos`
   marker) or rejects. The exact address itself is written to
   `donationPrivate` at pickup confirmation (step 3), so before
   that there is nothing for the marker to reveal. Exclusive
   listings are fully allocated by one approval; divisible
   listings keep the remainder requestable.
3. **Coordinate.** Donor confirms the pickup time
   (`approved → scheduled`); either participant proposes a
   reschedule, reports a no-show (`→ noShow`, back to `scheduled`
   on re-confirmation), or cancels with a reason. The donor may
   set a per-request pickup code/instructions in
   `pickupRequestPrivate` and/or confirm handover on the request.
4. **Collect.** The NGO records collection
   (`scheduled → collected`) only with the donor's handover
   confirmation already present, or a code guess in
   `pickupCodeAttempts` matching the donor-only code (max 5
   attempts; the comparison happens in rules/Functions, the NGO
   never reads the code). Refusing unsafe food at handover is
   `scheduled → cancelled` with a `collectionRejection`; the
   refused quantity stays in `allocatedQuantity`.
5. **Distribute.** The NGO records distribution
   (`collected → delivered`) with quantities reconciling against
   what was collected; a remainder needs a `distributionException`
   or note, and a `distributionRecords/{requestId}` document is
   written in the same batch.
6. **Dispute / expire.** A participant opens a dispute from an
   allocation-holding status, recording `statusBeforeDispute`; an
   admin closes it back to the interrupted status or cancelled —
   an admin write on a request (with pending-close on removal and
   expiry; monitoring/moderation only — never approve/collect,
   DEC-06). Requests expire after the safe-use deadline (DEC-04).
   Terminal transitions release the lock and deactivate the
   `approvedNgos` marker, ending the NGO's private-address access.
7. **History.** Every transition appends a `pickupEvents` document
   and a `notifications` document for the other participant (or the
   Admin role for disputes). Neither ever carries the exact
   address, instructions or code.

Multi-document writes (request + lock, approval + allocation +
counters + marker, delivery + distribution record, terminal
transition + lock release + marker deactivation) are single
batches/transactions; the rules validate the post-batch state with
`getAfter()`.

## Enforcement layers

- **Client (Dart):** workflow state machines, input validation,
  batch construction. Convenience and UX only — never trusted.
- **Firestore rules (`firestore.rules`):** the client-facing
  security boundary until Functions deploy. Participant/admin
  reads, eligibility, anti-spoofing (ids copied from the real
  donation/request), duplicate lock, counter arithmetic and the
  exact approval delta, legal transitions, private/code
  separation, append-only events, admin monitoring-only. See
  `firestore-rules.md` for the full list and emulator checklist.
- **Cloud Functions (source in `functions/`, not deployed):** the
  target enforcement layer. Covers what rules cannot express:
  - the NGO's Auth `email_verified` re-check at approval (the
    donor's token cannot read another user's Auth record; rules
    check the trusted documents and the `users.emailVerified`
    mirror if present, but Auth is authoritative);
  - full counter/status derivation by summing all allocations
    (rules check arithmetic and the approval delta only);
  - free-text content validation (event descriptions,
    notification bodies must not embed private data);
  - scheduled expiry, claim mirroring (DEC-10), audit logging and
    FCM fan-out.

Until Functions deploy, those four items are known, documented
gaps in client-direct enforcement — not silently assumed safe.

## Deployment blockers

- **Rules deploy is owner-only.** `firebase deploy --only
  firestore:rules` runs only on the owner's explicit approval,
  after the emulator checklist in `firestore-rules.md` passes.
  Nothing in Phase 6 has been deployed; no Console changes.
- **Functions need Blaze + DEC-09.** Cloud Functions deployment
  requires Blaze billing approval (DEC-05) and the pending DEC-09
  (Functions language/region) decision. Until then Functions are
  source/tests/docs only, custom claims are not mirrored (admin
  rule branches stay closed — fail closed), and newly registered
  users still depend on trusted provisioning for their role.
- **NGO email recheck limitation.** As above: approval-time Auth
  email verification of the NGO is only enforceable by trusted
  logic. The rules' trusted-document check is the interim
  boundary.
- **Legacy donations.** Phase 5 documents without counters gain
  them automatically on their first Phase 6 request or owner
  edit; no backfill is required, but the emulator checklist
  should cover the legacy path before rules deploy.

## Client sync (DonorState)

The app keeps the DEC-08 synchronous cache; every workflow action
diffs the cache before/after and queues one atomic
`PickupSyncBatch` through `FirestorePickupRequestRepository`
(shared serialised queue with donation content writes, so a
donation create lands before any request referencing it). On
sign-in the actor-scoped snapshot (requests, referenced donations,
events, notifications) replaces the cache; sign-out clears it.
A refused batch (for example a wrong pickup code entered on the
NGO's device, which never holds the code) surfaces
`pickupSyncError` and reloads the persisted snapshot. Admin
alerts are role-addressed (`recipientUid: null`,
`recipientRole: 'Admin'`). Client-triggered expiry persists only
when the donation's donor or an admin triggers it; an NGO
browsing an expired listing updates its local cache only, and the
scheduled `expireDonations` Function is authoritative once
deployed. Issue-report records themselves remain in-memory in
Phase 6 — the dispute status transition they drive persists, but
cross-device report review needs a later phase.
