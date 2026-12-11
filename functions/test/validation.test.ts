/**
 * Unit tests for the trusted-logic rules (`src/validation.ts`).
 *
 * Run with `npm test` (builds first, then `node --test` on the
 * compiled output). No live project, emulator or credentials are
 * needed: the module under test is dependency-free, so these run
 * anywhere Node runs — including this VM and the owner's Windows
 * machine.
 *
 * The handler wiring in `src/index.ts` (callable plumbing, Admin
 * SDK calls, transactions) is NOT covered here: it needs the
 * Functions emulator or a deployed project. It is reviewed by
 * reading, and exercised end-to-end on Windows after deployment
 * (see README.md).
 */

import test from "node:test";
import assert from "node:assert/strict";
import {
  parseRequestedRole,
  canonicalRoleLabel,
  isValidVerificationTransition,
  validateVerificationDecision,
  validateAccountStatusChange,
  isOwnerUid,
  ValidationError,
} from "../src/validation";

function throwsValidation(fn: () => unknown, code: string, message: string) {
  assert.throws(
    fn,
    (error: unknown) =>
      error instanceof ValidationError &&
      error.code === code &&
      (error as Error).message.includes(message),
  );
}

test("registration accepts only Donor and NGO roles", () => {
  assert.equal(parseRequestedRole("donor"), "donor");
  assert.equal(parseRequestedRole("NGO"), "ngo");
  assert.equal(parseRequestedRole("  Donor  "), "donor");
  assert.equal(canonicalRoleLabel("donor"), "Donor");
  assert.equal(canonicalRoleLabel("ngo"), "NGO");
  throwsValidation(
    () => parseRequestedRole("admin"),
    "invalid-argument",
    "Only Donor and NGO accounts can register",
  );
  throwsValidation(
    () => parseRequestedRole("superuser"),
    "invalid-argument",
    "Only Donor and NGO accounts can register",
  );
  throwsValidation(
    () => parseRequestedRole(undefined),
    "invalid-argument",
    "A role is required",
  );
});

test("verification transitions match the app's table (FR-23)", () => {
  // Allowed.
  assert.equal(isValidVerificationTransition("pending", "verified"), true);
  assert.equal(isValidVerificationTransition("pending", "rejected"), true);
  assert.equal(isValidVerificationTransition("verified", "suspended"), true);
  assert.equal(isValidVerificationTransition("suspended", "verified"), true);
  // Refused: every other pair, including self-verification from draft.
  assert.equal(isValidVerificationTransition("notSubmitted", "verified"), false);
  assert.equal(isValidVerificationTransition("rejected", "suspended"), false);
  assert.equal(isValidVerificationTransition("pending", "suspended"), false);
  assert.equal(isValidVerificationTransition("verified", "rejected"), false);
  assert.equal(isValidVerificationTransition("verified", "verified"), false);
  assert.equal(isValidVerificationTransition("rejected", "verified"), false);
  assert.equal(isValidVerificationTransition("suspended", "rejected"), false);

  validateVerificationDecision("pending", "verified", "");
  validateVerificationDecision("pending", "rejected", "Incomplete papers.");
  throwsValidation(
    () => validateVerificationDecision("notSubmitted", "verified", ""),
    "failed-precondition",
    "cannot be changed",
  );
  throwsValidation(
    () => validateVerificationDecision("pending", "rejected", "  "),
    "invalid-argument",
    "give a reason",
  );
  throwsValidation(
    () => validateVerificationDecision("verified", "suspended", ""),
    "invalid-argument",
    "give a reason",
  );
  throwsValidation(
    () => validateVerificationDecision("pending", "rejected", "x".repeat(301)),
    "invalid-argument",
    "300 characters or fewer",
  );
});

test("account-status guards match the app's suspend/activate rules", () => {
  const base = {
    targetUid: "user-1",
    callerUid: "admin-1",
    targetRole: "NGO",
    targetStatus: "active" as const,
    newStatus: "suspended" as const,
    activeAdminCount: 1,
    reason: "Spam listings.",
  };
  validateAccountStatusChange(base);

  // Cannot suspend yourself.
  throwsValidation(
    () =>
      validateAccountStatusChange({ ...base, targetUid: "admin-1" }),
    "failed-precondition",
    "cannot suspend your own account",
  );
  // Cannot suspend the only active admin.
  throwsValidation(
    () =>
      validateAccountStatusChange({
        ...base,
        targetRole: "Admin",
        activeAdminCount: 0,
      }),
    "failed-precondition",
    "only administrator account",
  );
  // Another active admin makes suspending one admin fine.
  validateAccountStatusChange({
    ...base,
    targetRole: "Admin",
    activeAdminCount: 1,
  });
  // A reason is required, and it has a length limit.
  throwsValidation(
    () => validateAccountStatusChange({ ...base, reason: "   " }),
    "invalid-argument",
    "reason is required",
  );
  throwsValidation(
    () => validateAccountStatusChange({ ...base, reason: "x".repeat(301) }),
    "invalid-argument",
    "300 characters or fewer",
  );
  // Only an active account can be suspended; only a suspended one
  // reactivated.
  throwsValidation(
    () =>
      validateAccountStatusChange({ ...base, targetStatus: "suspended" }),
    "failed-precondition",
    "Only an active account can be suspended",
  );
  validateAccountStatusChange({
    ...base,
    targetStatus: "suspended",
    newStatus: "active",
  });
  throwsValidation(
    () =>
      validateAccountStatusChange({
        ...base,
        targetStatus: "active",
        newStatus: "active",
      }),
    "failed-precondition",
    "Only a suspended account can be activated",
  );
  // An unknown status value is refused.
  throwsValidation(
    () =>
      validateAccountStatusChange({
        ...base,
        newStatus: "deleted" as never,
      }),
    "invalid-argument",
    "active or suspended",
  );
});

test("owner check needs the configured owner UID", () => {
  assert.equal(isOwnerUid("owner-1", "owner-1"), true);
  assert.equal(isOwnerUid("admin-1", "owner-1"), false);
  assert.equal(isOwnerUid("owner-1", undefined), false);
  assert.equal(isOwnerUid(undefined, "owner-1"), false);
});

/* Phase 6 — pickup workflow rules. */
import {
  checkActiveLock,
  deriveDonationCounters,
  deriveDonationStatus,
  evaluateCollectionAttempt,
  isDonationExpirable,
  isRequestExpirable,
  isValidRequestTransition,
  maxPickupCodeAttempts,
  requestHoldsAllocation,
  validateApprovalAllocation,
  validateCancelPickup,
  validateCollectionQuantity,
  validateConfirmedPickupTime,
  validateDistribution,
  validateExpiryEligibility,
  validatePickupEligibility,
  validateRequestQuantityTime,
  validateRequestTransition,
  isDonorConfirmedHandover,
  validateCollectionRefusal,
  donationStatusLabel,
  requestStatusLabel,
  type DonationWindow,
} from "../src/validation";

const NOW = 1_700_000_000_000;
const HOUR = 3_600_000;
const divisibleDonation: DonationWindow = {
  status: "available", totalQuantity: 100, divisible: true,
  remainingQuantity: 100, pickupStartMs: NOW, pickupEndMs: NOW + 4 * HOUR,
  safeUseDeadlineMs: NOW + 6 * HOUR,
};
const wholeLot: DonationWindow = { ...divisibleDonation, divisible: false };

test("pickup eligibility: email and NGO verification are separate gates", () => {
  const base = { role: "NGO", accountStatus: "active",
    emailVerified: true, ngoVerificationStatus: "verified",
    ngoUid: "ngo-1", donorUid: "donor-1" };
  validatePickupEligibility(base);
  // Verified NGO but unverified email: refused.
  throwsValidation(() => validatePickupEligibility(
    { ...base, emailVerified: false }),
    "failed-precondition", "Verify your email");
  // Verified email but NGO only pending/suspended: refused.
  throwsValidation(() => validatePickupEligibility(
    { ...base, ngoVerificationStatus: "pending" }),
    "failed-precondition", "verified NGO");
  throwsValidation(() => validatePickupEligibility(
    { ...base, ngoVerificationStatus: "suspended" }),
    "failed-precondition", "verified NGO");
  // Donor/Admin roles and suspended accounts never request.
  throwsValidation(() => validatePickupEligibility(
    { ...base, role: "Donor" }), "permission-denied", "Only an NGO");
  throwsValidation(() => validatePickupEligibility(
    { ...base, role: "Admin" }), "permission-denied", "Only an NGO");
  throwsValidation(() => validatePickupEligibility(
    { ...base, accountStatus: "suspended" }),
    "permission-denied", "not active");
  throwsValidation(() => validatePickupEligibility(
    { ...base, donorUid: "ngo-1" }),
    "failed-precondition", "your own donation");
  // Approval recheck is the same function on fresh values: an NGO
  // suspended after submitting now fails.
  throwsValidation(() => validatePickupEligibility(
    { ...base, ngoVerificationStatus: "suspended",
      emailVerified: true }),
    "failed-precondition", "verified NGO");
});

test("request quantity/time: divisible, whole-lot, window, deadline", () => {
  assert.deepEqual(validateRequestQuantityTime({
    requestedQuantity: 40, proposedPickupTimeMs: NOW + HOUR,
    donation: divisibleDonation, nowMs: NOW }),
    { quantity: 40, proposedPickupTimeMs: NOW + HOUR });
  throwsValidation(() => validateRequestQuantityTime({
    requestedQuantity: 101, proposedPickupTimeMs: NOW + HOUR,
    donation: divisibleDonation, nowMs: NOW }),
    "failed-precondition", "more than what remains");
  throwsValidation(() => validateRequestQuantityTime({
    requestedQuantity: 0, proposedPickupTimeMs: NOW + HOUR,
    donation: divisibleDonation, nowMs: NOW }),
    "invalid-argument", "greater than zero");
  // Remaining (after other allocations) bounds a divisible request.
  throwsValidation(() => validateRequestQuantityTime({
    requestedQuantity: 40, proposedPickupTimeMs: NOW + HOUR,
    donation: { ...divisibleDonation, status: "partiallyReserved",
      remainingQuantity: 30 }, nowMs: NOW }),
    "failed-precondition", "more than what remains");
  // Non-divisible: whole lot only.
  validateRequestQuantityTime({ requestedQuantity: 100,
    proposedPickupTimeMs: NOW + HOUR, donation: wholeLot, nowMs: NOW });
  throwsValidation(() => validateRequestQuantityTime({
    requestedQuantity: 50, proposedPickupTimeMs: NOW + HOUR,
    donation: wholeLot, nowMs: NOW }),
    "invalid-argument", "not divisible");
  // Time: past, outside window, after deadline, non-requestable.
  for (const t of [NOW - 1, NOW + 5 * HOUR]) {
    assert.throws(() => validateRequestQuantityTime({
      requestedQuantity: 10, proposedPickupTimeMs: t,
      donation: divisibleDonation, nowMs: NOW }), ValidationError);
  }
  throwsValidation(() => validateRequestQuantityTime({
    requestedQuantity: 10, proposedPickupTimeMs: NOW + HOUR,
    donation: { ...divisibleDonation, status: "reserved",
      remainingQuantity: 0 }, nowMs: NOW }),
    "failed-precondition", "cannot accept");
  throwsValidation(() => validateRequestQuantityTime({
    requestedQuantity: 10, proposedPickupTimeMs: NOW + HOUR,
    donation: divisibleDonation, nowMs: NOW + 7 * HOUR }),
    "failed-precondition", "safe-use deadline");
  assert.equal(validateConfirmedPickupTime(
    NOW + 2 * HOUR, divisibleDonation, NOW), NOW + 2 * HOUR);
  assert.throws(() => validateConfirmedPickupTime(
    NOW + 5 * HOUR, divisibleDonation, NOW), ValidationError);
});

test("active lock: duplicate refused, same-id replay is idempotent", () => {
  assert.equal(checkActiveLock(null, "r1"), false);
  assert.equal(checkActiveLock(
    { status: "released", requestId: "r0" }, "r1"), false);
  assert.equal(checkActiveLock(
    { status: "active", requestId: "r1" }, "r1"), true);
  throwsValidation(() => checkActiveLock(
    { status: "active", requestId: "r0" }, "r1"),
    "already-exists", "already have an active");
});

test("approval allocation: exclusive whole-lot vs divisible cap", () => {
  const base = { allocatedQuantity: 0, requestedQuantity: 40,
    hasActiveAllocation: false, sameNgoHasActiveAllocation: false,
    nowMs: NOW };
  assert.deepEqual(validateApprovalAllocation(
    { ...base, donation: divisibleDonation }),
    { reservedQuantity: 40, allocatedDelta: 40 });
  // Divisible cap: allocated + requested must not exceed total.
  validateApprovalAllocation({ ...base, donation:
    { ...divisibleDonation, status: "partiallyReserved",
      remainingQuantity: 40 }, allocatedQuantity: 60,
    hasActiveAllocation: true });
  throwsValidation(() => validateApprovalAllocation({ ...base,
    donation: { ...divisibleDonation, status: "partiallyReserved",
      remainingQuantity: 39 }, allocatedQuantity: 61,
    hasActiveAllocation: true }),
    "failed-precondition", "more than what remains");
  // Same NGO cannot hold a second allocation.
  throwsValidation(() => validateApprovalAllocation({ ...base,
    donation: divisibleDonation, sameNgoHasActiveAllocation: true }),
    "failed-precondition", "already has an allocation");
  // Non-divisible reserves the whole lot, exclusively.
  assert.deepEqual(validateApprovalAllocation({ ...base,
    donation: wholeLot, requestedQuantity: 100 }),
    { reservedQuantity: 100, allocatedDelta: 100 });
  throwsValidation(() => validateApprovalAllocation({ ...base,
    donation: wholeLot, requestedQuantity: 100,
    hasActiveAllocation: true, allocatedQuantity: 100 }),
    "failed-precondition", "already reserved");
  // Refused quantity stays allocated: a non-divisible donation
  // with a refused allocation (allocated = full lot, no active
  // allocation) cannot be approved again, and a divisible cap
  // counts refused quantity in allocated.
  throwsValidation(() => validateApprovalAllocation({ ...base,
    donation: { ...wholeLot, status: "available",
      remainingQuantity: 0 },
    requestedQuantity: 100, allocatedQuantity: 100,
    hasActiveAllocation: false }),
    "failed-precondition", "fully allocated");
  throwsValidation(() => validateApprovalAllocation({ ...base,
    donation: { ...divisibleDonation, status: "partiallyReserved",
      remainingQuantity: 30 }, allocatedQuantity: 70,
    hasActiveAllocation: false }),
    "failed-precondition", "more than what remains");
  // Approval after the deadline is refused even if submit was fine.
  throwsValidation(() => validateApprovalAllocation({ ...base,
    donation: divisibleDonation, nowMs: NOW + 7 * HOUR }),
    "failed-precondition", "safe-use deadline");
});

test("request transitions match DEC-12; pending holds nothing", () => {
  assert.equal(requestHoldsAllocation("pending"), false);
  assert.equal(requestHoldsAllocation("approved"), true);
  assert.equal(isValidRequestTransition("pending", "approved"), true);
  assert.equal(isValidRequestTransition("pending", "collected"), false);
  assert.equal(isValidRequestTransition("approved", "scheduled"), true);
  assert.equal(isValidRequestTransition("scheduled", "collected"), true);
  assert.equal(isValidRequestTransition("collected", "delivered"), true);
  assert.equal(isValidRequestTransition("delivered", "cancelled"), false);
  assert.equal(isValidRequestTransition("rejected", "approved"), false);
  assert.equal(isValidRequestTransition("noShow", "scheduled"), true);
  assert.equal(isValidRequestTransition("disputed", "cancelled"), true);
  validateRequestTransition("pending", "expired");
  throwsValidation(() => validateRequestTransition("pending", "delivered"),
    "failed-precondition", "cannot become");
});

test("donation counters and status derivation", () => {
  // allocated = committed active + refused, NOT reserved +
  // collected: 40 refused + 10 collected of 100 leaves 50.
  assert.deepEqual(deriveDonationCounters(100, 50, 0, 10),
    { allocatedQuantity: 50, reservedQuantity: 0,
      collectedQuantity: 10, remainingQuantity: 50 });
  // Collection shortfall stays allocated: reserved 40 collected
  // 25 -> allocated 40, remaining 60 (not 75).
  assert.deepEqual(deriveDonationCounters(100, 40, 0, 25),
    { allocatedQuantity: 40, reservedQuantity: 0,
      collectedQuantity: 25, remainingQuantity: 60 });
  throwsValidation(() => deriveDonationCounters(100, 110, 80, 30),
    "failed-precondition", "exceeds the donation total");
  throwsValidation(() => deriveDonationCounters(100, 40, 50, 0),
    "failed-precondition", "over-allocate");
  const s = (allocated: number, reserved: number, collected: number,
    currentStatus: "available" | "underReview" | "expired" =
      "available",
    flags: { allDelivered?: boolean; closedByExpiry?: boolean;
      justRefused?: boolean;
      justCollected?: boolean; expiring?: boolean } = {}) =>
    deriveDonationStatus({
      currentStatus, totalQuantity: 100,
      allocatedQuantity: allocated, reservedQuantity: reserved,
      collectedQuantity: collected, ...flags });
  assert.equal(s(0, 0, 0), "available");
  assert.equal(s(40, 40, 0), "partiallyReserved");
  assert.equal(s(100, 100, 0), "reserved");
  // Reserved with nothing remaining (rest refused) is reserved.
  assert.equal(s(100, 40, 0), "reserved");
  assert.equal(s(50, 40, 10), "partiallyCollected");
  assert.equal(s(100, 0, 100), "collected");
  // Shortfall collection with nothing left is collected, and
  // completed once delivered — collected need not equal total.
  assert.equal(s(100, 0, 60), "collected");
  assert.equal(s(100, 0, 60, "available", { allDelivered: true }),
    "completed");
  // Delivered but quantity still requestable: partiallyCollected.
  assert.equal(s(40, 0, 40, "available", { allDelivered: true }),
    "partiallyCollected");
  // ...unless expiry already closed collection.
  assert.equal(s(40, 0, 40, "available",
    { allDelivered: true, closedByExpiry: true }), "completed");
  // Fully refused closes as cancelled; partly refused reopens.
  assert.equal(s(100, 0, 0, "available", { justRefused: true }),
    "cancelled");
  assert.equal(s(40, 0, 0, "available", { justRefused: true }),
    "available");
  // Expiry: uncollected expires, collected continues.
  assert.equal(s(40, 0, 0, "available", { expiring: true }),
    "expired");
  assert.equal(s(100, 0, 60, "available", { expiring: true }),
    "collected");
  assert.equal(s(0, 0, 0, "underReview", { expiring: true }),
    "expired");
  // Moderation/expiry states are preserved, not derived away.
  assert.equal(s(0, 0, 0, "underReview"), "underReview");
  assert.equal(s(0, 0, 0, "expired"), "expired");
});

test("collection: code, lock after 5, donor-confirmed, quantity", () => {
  const base = { expectedCode: "123456", failedCodeAttempts: 0,
    donorConfirmedRecorded: false };
  assert.deepEqual(evaluateCollectionAttempt(
    { ...base, pickupCode: "123456" }),
    { ok: true, method: "pickupCode" });
  assert.deepEqual(evaluateCollectionAttempt(
    { ...base, pickupCode: "000000" }),
    { ok: false, failedCodeAttempts: 1, codeLocked: false,
      message: "Incorrect pickup code." });
  const locking = evaluateCollectionAttempt(
    { ...base, pickupCode: "000000",
      failedCodeAttempts: maxPickupCodeAttempts - 1 });
  assert.equal(locking.ok, false);
  if (!locking.ok) assert.equal(locking.codeLocked, true);
  // Locked: even the correct code is refused.
  const locked = evaluateCollectionAttempt(
    { ...base, pickupCode: "123456",
      failedCodeAttempts: maxPickupCodeAttempts });
  assert.equal(locked.ok, false);
  // Donor-confirmed handover (already recorded) bypasses a locked code.
  assert.deepEqual(evaluateCollectionAttempt(
    { ...base, failedCodeAttempts: maxPickupCodeAttempts,
      donorConfirmedRecorded: true }),
    { ok: true, method: "donorConfirmed" });
  throwsValidation(() => evaluateCollectionAttempt(
    { ...base, pickupCode: "12345" }),
    "invalid-argument", "6-digit");
  throwsValidation(() => evaluateCollectionAttempt(
    { ...base, pickupCode: "123456", expectedCode: "" }),
    "failed-precondition", "No pickup code");
  assert.equal(validateCollectionQuantity(40, 40), 40);
  assert.equal(validateCollectionQuantity(25, 40), 25);
  throwsValidation(() => validateCollectionQuantity(41, 40),
    "invalid-argument", "cannot exceed the reserved");
  // Zero collected is recordable (planner allows 0..requested);
  // negative is not.
  assert.equal(validateCollectionQuantity(0, 40), 0);
  throwsValidation(() => validateCollectionQuantity(-1, 40),
    "invalid-argument", "collected quantity");
});

test("handover shape, collection refusal, event labels", () => {
  const donor = { method: "donorConfirmed", confirmedAt: NOW,
    confirmedById: "donor-1", reason: "Code unreadable." };
  assert.equal(isDonorConfirmedHandover(donor, "donor-1"), true);
  // Old/wrong shapes are not collection proof.
  assert.equal(isDonorConfirmedHandover(
    { method: "donorFallback", recordedByUid: "donor-1" },
    "donor-1"), false);
  assert.equal(isDonorConfirmedHandover(
    { ...donor, confirmedById: "ngo-1" }, "donor-1"), false);
  assert.equal(isDonorConfirmedHandover(
    { ...donor, reason: " " }, "donor-1"), false);
  assert.equal(isDonorConfirmedHandover(null, "donor-1"), false);
  assert.deepEqual(validateCollectionRefusal(
    "temperatureStorage", ""),
    { reason: "temperatureStorage", note: "",
      decisionReason: "Not accepted at collection: " +
        "Temperature or storage concern" });
  assert.equal(validateCollectionRefusal("other", "Mould visible.")
    .decisionReason,
    "Not accepted at collection: Other issue: Mould visible.");
  throwsValidation(() => validateCollectionRefusal("other", ""),
    "invalid-argument", "give a reason");
  throwsValidation(() => validateCollectionRefusal("spoiled", ""),
    "invalid-argument", "not accepted");
  // Event status fields store Dart labels.
  assert.equal(donationStatusLabel.partiallyReserved,
    "Partially reserved");
  assert.equal(donationStatusLabel.underReview, "Under review");
  assert.equal(requestStatusLabel.noShow, "No-show");
});

test("distribution: caps, exception on shortfall, beneficiaries", () => {
  const base = { status: "collected" as const, collectedQuantity: 40 };
  assert.deepEqual(validateDistribution({ ...base,
    distributedQuantity: 40, beneficiaryCount: 12 }),
    { distributedQuantity: 40, beneficiaryCount: 12,
      remainingAfterDistribution: 0, distributionNote: "",
      distributionException: null });
  // Shortfall needs a DistributionException enum, not just a note.
  assert.deepEqual(validateDistribution({ ...base,
    distributedQuantity: 35, beneficiaryCount: 10,
    distributionException: "spoiled" }),
    { distributedQuantity: 35, beneficiaryCount: 10,
      remainingAfterDistribution: 5, distributionNote: "",
      distributionException: "spoiled" });
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 35, beneficiaryCount: 10,
    distributionNote: "5 spoiled." }),
    "invalid-argument", "not fully distributed");
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 35, distributionException: "other" }),
    "invalid-argument", "give a reason");
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 35, distributionException: "lost" }),
    "invalid-argument", "not fully distributed");
  // Distributed + remaining cannot exceed collected.
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 35, remainingAfterDistribution: 10,
    distributionException: "retained" }),
    "invalid-argument", "together cannot be more");
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 41, beneficiaryCount: 10 }),
    "invalid-argument", "cannot exceed the collected");
  // Beneficiary count is optional aggregate data (null allowed).
  assert.equal(validateDistribution({ ...base,
    distributedQuantity: 40 }).beneficiaryCount, null);
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 40, beneficiaryCount: -1 }),
    "invalid-argument", "beneficiaries");
  throwsValidation(() => validateDistribution({ ...base,
    status: "scheduled", distributedQuantity: 40, beneficiaryCount: 1 }),
    "failed-precondition", "cannot become delivered");
});

test("cancel: withdraw vs participant cutoff; admin monitoring-only", () => {
  const base = { actorRole: "NGO", isParticipant: true,
    isRequestingNgo: true, reason: "", nowMs: NOW,
    scheduledPickupTimeMs: NOW + 2 * HOUR };
  // Pending withdraw by the requesting NGO, reason optional.
  validateCancelPickup({ ...base, status: "pending" });
  throwsValidation(() => validateCancelPickup({ ...base,
    status: "pending", actorRole: "Donor", isRequestingNgo: false }),
    "permission-denied", "withdraw");
  // Approved: reason mandatory, before the scheduled time.
  validateCancelPickup({ ...base, status: "scheduled",
    reason: "Vehicle broke down." });
  throwsValidation(() => validateCancelPickup(
    { ...base, status: "approved" }),
    "invalid-argument", "give a reason");
  throwsValidation(() => validateCancelPickup({ ...base,
    status: "scheduled", reason: "Too late.",
    nowMs: NOW + 2 * HOUR }),
    "failed-precondition", "no longer be cancelled");
  // Non-participant and Admin are refused; disputed is admin-decided.
  throwsValidation(() => validateCancelPickup({ ...base,
    status: "approved", reason: "x", isParticipant: false,
    isRequestingNgo: false }),
    "permission-denied", "Only the donor or the NGO");
  throwsValidation(() => validateCancelPickup({ ...base,
    status: "approved", reason: "x", actorRole: "Admin" }),
    "permission-denied", "Administrators cannot cancel");
  throwsValidation(() => validateCancelPickup({ ...base,
    status: "disputed", reason: "x" }),
    "failed-precondition", "administrator decision");
  throwsValidation(() => validateCancelPickup({ ...base,
    status: "collected", reason: "x" }),
    "failed-precondition", "cannot become cancelled");
});

test("expiry eligibility (DEC-04)", () => {
  const deadline = NOW + 6 * HOUR;
  assert.equal(isDonationExpirable("available", deadline, deadline), false);
  assert.equal(isDonationExpirable("available", deadline + 1, deadline), true);
  assert.equal(isDonationExpirable("reserved", deadline + 1, deadline), true);
  assert.equal(isDonationExpirable("collected", deadline + 1, deadline), false);
  assert.equal(isDonationExpirable("completed", deadline + 1, deadline), false);
  assert.equal(isDonationExpirable("draft", deadline + 1, deadline), false);
  assert.equal(isRequestExpirable("pending", deadline + 1, deadline), true);
  assert.equal(isRequestExpirable("scheduled", deadline + 1, deadline), true);
  assert.equal(isRequestExpirable("collected", deadline + 1, deadline), false);
  assert.equal(isRequestExpirable("delivered", deadline + 1, deadline), false);
  validateExpiryEligibility("partiallyReserved", deadline + 1, deadline);
  throwsValidation(() => validateExpiryEligibility(
    "available", NOW, deadline),
    "failed-precondition", "has not passed");
  throwsValidation(() => validateExpiryEligibility(
    "completed", deadline + 1, deadline),
    "failed-precondition", "cannot expire");
});
