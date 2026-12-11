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

/* Phase 8 — security audit fixes (Functions slice). */
import {
  chunkArray,
  effectiveFailedCodeAttempts,
  expirableDonationStatuses,
  expiryChunkSize,
  parseAccountStatus,
  parseVerificationDecision,
  planCompleteRegistration,
  planProvisionAdmin,
  validateAdminAuthority,
  validateAdminPassword,
  validateBoundedText,
  validateNgoReviewTarget,
  validatePickupPrivateDetails,
  validateRegistrationInput,
} from "../src/validation";

test("phase8 admin authority: active doc + enabled auth, no mismatch", () => {
  const base = { claimRole: "Admin", documentRole: "Admin",
    accountStatus: "active", authDisabled: false };
  validateAdminAuthority(base);
  // Missing claim tolerated only with active Admin doc + enabled Auth.
  validateAdminAuthority({ ...base, claimRole: undefined });
  // Claim-only (demoted document) is refused.
  throwsValidation(() => validateAdminAuthority(
    { ...base, documentRole: "Donor" }),
    "permission-denied", "Only an administrator");
  // Suspended admin document is refused even with a stale claim.
  throwsValidation(() => validateAdminAuthority(
    { ...base, accountStatus: "suspended" }),
    "permission-denied", "Only an administrator");
  // Disabled Auth user is refused.
  throwsValidation(() => validateAdminAuthority(
    { ...base, authDisabled: true }),
    "permission-denied", "Only an administrator");
  // Claim/document mismatch fails closed.
  throwsValidation(() => validateAdminAuthority(
    { ...base, claimRole: "NGO" }),
    "permission-denied", "Only an administrator");
  // Token issued before revocation is refused; after is fine.
  throwsValidation(() => validateAdminAuthority(
    { ...base, tokenAuthTimeSec: 100, tokensValidAfterMs: 200_000 }),
    "permission-denied", "Only an administrator");
  validateAdminAuthority(
    { ...base, tokenAuthTimeSec: 300, tokensValidAfterMs: 200_000 });
});

test("phase8 account status: strict enum, corrupt stored status", () => {
  assert.equal(parseAccountStatus("active"), "active");
  assert.equal(parseAccountStatus("suspended"), "suspended");
  for (const bad of ["deleted", "Active", "", 1, null, undefined]) {
    throwsValidation(() => parseAccountStatus(bad),
      "invalid-argument", "active or suspended");
  }
  const base = { targetUid: "u1", callerUid: "a1", targetRole: "NGO",
    newStatus: "suspended" as const, activeAdminCount: 1,
    reason: "Spam." };
  validateAccountStatusChange({ ...base, targetStatus: "active" });
  // A stored status outside the enum fails closed, never coerced.
  throwsValidation(() => validateAccountStatusChange(
    { ...base, targetStatus: "deleted" }),
    "failed-precondition", "unrecognised status");
  // Role-less (pre-registration) accounts can be suspended.
  validateAccountStatusChange(
    { ...base, targetRole: "", targetStatus: "active" });
});

test("phase8 registration input caps and donorType enum", () => {
  assert.deepEqual(validateRegistrationInput({
    role: "donor", displayName: "  Amina  ", phone: "0300",
    donorType: "Bakery" }),
    { displayName: "Amina", phone: "0300", donorType: "Bakery" });
  assert.deepEqual(validateRegistrationInput({
    role: "ngo", displayName: "Hope Kitchen", phone: undefined,
    donorType: undefined }),
    { displayName: "Hope Kitchen", phone: "", donorType: "" });
  assert.equal(validateRegistrationInput({
    role: "donor", displayName: "A", phone: "", donorType: "",
  }).donorType, "Household");
  throwsValidation(() => validateRegistrationInput({
    role: "donor", displayName: "x".repeat(101), phone: "",
    donorType: "" }), "invalid-argument", "100 characters or fewer");
  throwsValidation(() => validateRegistrationInput({
    role: "donor", displayName: "  ", phone: "", donorType: "" }),
    "invalid-argument", "A name is required");
  throwsValidation(() => validateRegistrationInput({
    role: "ngo", displayName: "Hope", phone: "1".repeat(33),
    donorType: "" }), "invalid-argument", "32 characters or fewer");
  throwsValidation(() => validateRegistrationInput({
    role: "donor", displayName: "A", phone: "", donorType: "Hotel" }),
    "invalid-argument", "donor type from the list");
  throwsValidation(() => validateRegistrationInput({
    role: "donor", displayName: 42, phone: "", donorType: "" }),
    "invalid-argument", "A name is invalid");
});

test("phase8 registration plan preserves suspension/verification", () => {
  // Fresh account.
  assert.deepEqual(planCompleteRegistration({
    role: "ngo", existingRole: undefined,
    existingAccountStatus: undefined,
    existingVerificationStatus: undefined, authDisabled: false }),
    { accountStatus: "active", verificationStatus: "notSubmitted",
      enforceDisabled: false });
  // Pre-suspended role-less account stays suspended + disabled,
  // and an existing NGO verification is not reset.
  assert.deepEqual(planCompleteRegistration({
    role: "ngo", existingRole: "",
    existingAccountStatus: "suspended",
    existingVerificationStatus: "verified", authDisabled: true }),
    { accountStatus: "suspended", verificationStatus: "verified",
      enforceDisabled: true });
  // Suspended document but Auth still enabled: enforce disabling.
  assert.equal(planCompleteRegistration({
    role: "donor", existingRole: "",
    existingAccountStatus: "suspended",
    existingVerificationStatus: undefined, authDisabled: false,
  }).enforceDisabled, true);
  // Disabled Auth with no matching suspension fails closed.
  throwsValidation(() => planCompleteRegistration({
    role: "donor", existingRole: undefined,
    existingAccountStatus: undefined,
    existingVerificationStatus: undefined, authDisabled: true }),
    "permission-denied", "disabled");
  // Already-roled and corrupt states are refused.
  throwsValidation(() => planCompleteRegistration({
    role: "donor", existingRole: "Admin",
    existingAccountStatus: "active",
    existingVerificationStatus: undefined, authDisabled: false }),
    "already-exists", "already has a role");
  throwsValidation(() => planCompleteRegistration({
    role: "ngo", existingRole: "",
    existingAccountStatus: "deleted",
    existingVerificationStatus: undefined, authDisabled: false }),
    "failed-precondition", "cannot complete registration");
  throwsValidation(() => planCompleteRegistration({
    role: "ngo", existingRole: "",
    existingAccountStatus: "active",
    existingVerificationStatus: "gold", authDisabled: false }),
    "failed-precondition", "cannot complete registration");
});

test("phase8 NGO review target must be an NGO; verify needs active", () => {
  validateNgoReviewTarget({ role: "NGO", accountStatus: "active",
    decision: "verified" });
  // Restrictive decisions may land on a suspended NGO account.
  validateNgoReviewTarget({ role: "NGO",
    accountStatus: "suspended", decision: "suspended" });
  validateNgoReviewTarget({ role: "NGO",
    accountStatus: "suspended", decision: "rejected" });
  throwsValidation(() => validateNgoReviewTarget(
    { role: "Donor", accountStatus: "active", decision: "verified" }),
    "failed-precondition", "not an NGO account");
  throwsValidation(() => validateNgoReviewTarget(
    { role: undefined, accountStatus: undefined,
      decision: "rejected" }),
    "failed-precondition", "not an NGO account");
  throwsValidation(() => validateNgoReviewTarget(
    { role: "NGO", accountStatus: "suspended", decision: "verified" }),
    "failed-precondition", "cannot be verified");
  assert.equal(parseVerificationDecision("verified"), "verified");
  throwsValidation(() => parseVerificationDecision("approved"),
    "invalid-argument", "verified, rejected or suspended");
  // Approval reason is optional but capped; non-string refused.
  assert.equal(validateVerificationDecision("pending", "verified",
    "  ok  "), "ok");
  throwsValidation(() => validateVerificationDecision(
    "pending", "verified", "x".repeat(301)),
    "invalid-argument", "300 characters or fewer");
  throwsValidation(() => validateVerificationDecision(
    "pending", "rejected", 42),
    "invalid-argument", "give a reason");
});

test("phase8 provisionAdmin password and suspended/disabled semantics", () => {
  assert.equal(validateAdminPassword("abcd1234"), "abcd1234");
  for (const bad of ["short1", "onlyletters", "12345678", 12345678,
    undefined]) {
    throwsValidation(() => validateAdminPassword(bad),
      "invalid-argument", "letter and a number");
  }
  assert.deepEqual(planProvisionAdmin({ created: true,
    existingAccountStatus: undefined, authDisabled: false }),
    { preserveCreatedAt: false, alreadyAdmin: false });
  assert.deepEqual(planProvisionAdmin({ created: false,
    existingRole: "Donor",
    existingAccountStatus: "active", authDisabled: false }),
    { preserveCreatedAt: true, alreadyAdmin: false });
  // Duplicate protection: already an active Admin is idempotent…
  assert.deepEqual(planProvisionAdmin({ created: false,
    existingRole: "Admin",
    existingAccountStatus: "active", authDisabled: false }),
    { preserveCreatedAt: true, alreadyAdmin: true });
  // …but a suspended/disabled Admin is still refused, never
  // silently reactivated by the idempotent path.
  throwsValidation(() => planProvisionAdmin({ created: false,
    existingRole: "Admin",
    existingAccountStatus: "suspended", authDisabled: false }),
    "failed-precondition", "not active");
  throwsValidation(() => planProvisionAdmin({ created: false,
    existingRole: "Admin",
    existingAccountStatus: "active", authDisabled: true }),
    "failed-precondition", "disabled");
  // Promotion never silently reactivates.
  throwsValidation(() => planProvisionAdmin({ created: false,
    existingAccountStatus: "suspended", authDisabled: true }),
    "failed-precondition", "disabled");
  throwsValidation(() => planProvisionAdmin({ created: false,
    existingAccountStatus: "suspended", authDisabled: false }),
    "failed-precondition", "not active");
  throwsValidation(() => validateBoundedText(
    "x".repeat(101), "A name", 100, false),
    "invalid-argument", "100 characters or fewer");
});

test("phase8 pickup-code attempts: one budget across both records", () => {
  assert.equal(effectiveFailedCodeAttempts(0, 0), 0);
  assert.equal(effectiveFailedCodeAttempts(null, undefined), 0);
  // Guesses spent on the client path count on the Functions path
  // and vice versa: the max wins, never the sum or the reset one.
  assert.equal(effectiveFailedCodeAttempts(0, 4), 4);
  assert.equal(effectiveFailedCodeAttempts(4, 1), 4);
  assert.equal(effectiveFailedCodeAttempts(5, 0), 5);
  // Malformed stored counts fail closed as locked.
  assert.equal(effectiveFailedCodeAttempts("0", 0),
    maxPickupCodeAttempts);
  assert.equal(effectiveFailedCodeAttempts(-1, 0),
    maxPickupCodeAttempts);
  assert.equal(effectiveFailedCodeAttempts(Number.NaN, 2),
    maxPickupCodeAttempts);
  // Cross-path exhaustion: 4 client-path failures + 1 wrong
  // Functions guess locks the code; the correct code then fails.
  const spent = effectiveFailedCodeAttempts(0, 4);
  const last = evaluateCollectionAttempt({
    pickupCode: "000000", expectedCode: "123456",
    failedCodeAttempts: spent, donorConfirmedRecorded: false });
  assert.equal(last.ok, false);
  if (!last.ok) assert.equal(last.codeLocked, true);
  const locked = evaluateCollectionAttempt({
    pickupCode: "123456", expectedCode: "123456",
    failedCodeAttempts: effectiveFailedCodeAttempts(5, 0),
    donorConfirmedRecorded: false });
  assert.equal(locked.ok, false);
});

test("phase8 pickup private details caps (address/instructions/contact)", () => {
  assert.deepEqual(validatePickupPrivateDetails({
    exactAddress: " 12 Main St ", pickupInstructions: " Gate B ",
    donorContact: "0300" }),
    { exactAddress: "12 Main St", pickupInstructions: "Gate B",
      donorContact: "0300" });
  throwsValidation(() => validatePickupPrivateDetails({
    exactAddress: "x".repeat(501), pickupInstructions: "Gate",
    donorContact: "" }),
    "invalid-argument", "500 characters or fewer");
  throwsValidation(() => validatePickupPrivateDetails({
    exactAddress: "12 Main St",
    pickupInstructions: "x".repeat(501), donorContact: "" }),
    "invalid-argument", "500 characters or fewer");
  throwsValidation(() => validatePickupPrivateDetails({
    exactAddress: "12 Main St", pickupInstructions: "Gate",
    donorContact: "x".repeat(201) }),
    "invalid-argument", "200 characters or fewer");
  throwsValidation(() => validatePickupPrivateDetails({
    exactAddress: "", pickupInstructions: "Gate", donorContact: "" }),
    "invalid-argument", "Pickup address is required");
});

test("phase8 eligibility recheck inputs: disabled NGO never eligible", () => {
  const base = { role: "NGO", accountStatus: "active",
    emailVerified: true, ngoVerificationStatus: "verified",
    ngoUid: "ngo-1", donorUid: "donor-1", authDisabled: false };
  validatePickupEligibility(base);
  throwsValidation(() => validatePickupEligibility(
    { ...base, authDisabled: true }),
    "permission-denied", "not active");
  // Confirm/collect recheck is this same gate on fresh values:
  // verification suspended after approval now fails.
  throwsValidation(() => validatePickupEligibility(
    { ...base, ngoVerificationStatus: "suspended" }),
    "failed-precondition", "verified NGO");
});

test("phase8 expiry planning: status filter and bounded chunks", () => {
  assert.deepEqual([...expirableDonationStatuses],
    ["available", "partiallyReserved", "reserved",
      "partiallyCollected", "underReview"]);
  for (const terminal of ["draft", "collected", "completed",
    "expired", "cancelled"] as const) {
    assert.equal(
      expirableDonationStatuses.includes(terminal), false);
  }
  const items = Array.from({ length: 123 }, (_, i) => i);
  const chunks = chunkArray(items, expiryChunkSize);
  assert.deepEqual(chunks.map((c) => c.length), [50, 50, 23]);
  assert.deepEqual(chunks.flat(), items);
  assert.deepEqual(chunkArray([], expiryChunkSize), []);
  // Worst-case writes per chunk stay under the 500-write cap.
  assert.ok(expiryChunkSize * 7 + 5 < 500);
  throwsValidation(() => chunkArray(items, 0),
    "invalid-argument", "positive integer");
});

test("phase8 parity: distribution caps, beneficiary cap, refuse reason", () => {
  const base = { status: "collected" as const, collectedQuantity: 40 };
  // Note up to 500 allowed, 501 refused.
  assert.equal(validateDistribution({ ...base,
    distributedQuantity: 40,
    distributionNote: "x".repeat(500) }).distributionNote.length, 500);
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 40, distributionNote: "x".repeat(501) }),
    "invalid-argument", "500 characters or fewer");
  // Exception reason capped at 100 before the enum check.
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 35,
    distributionException: "x".repeat(101) }),
    "invalid-argument", "100 characters or fewer");
  // Beneficiary count: integer, capped at 1,000,000.
  assert.equal(validateDistribution({ ...base,
    distributedQuantity: 40, beneficiaryCount: 1_000_000,
  }).beneficiaryCount, 1_000_000);
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 40, beneficiaryCount: 1_000_001 }),
    "invalid-argument", "beneficiaries");
  throwsValidation(() => validateDistribution({ ...base,
    distributedQuantity: 40, beneficiaryCount: 1.5 }),
    "invalid-argument", "beneficiaries");
  // Refusal decision reason (label + note) capped at 300 total.
  validateCollectionRefusal("other", "x".repeat(200));
  throwsValidation(() => validateCollectionRefusal(
    "other", "x".repeat(300)),
    "invalid-argument", "300 characters or fewer");
});

test("phase8 parity: pickup-time tolerance, window, deadline, whole-lot", () => {
  const wide: DonationWindow = { ...divisibleDonation,
    pickupStartMs: NOW - HOUR };
  // Within the 5-minute tolerance (rules parity) is allowed...
  validateRequestQuantityTime({ requestedQuantity: 10,
    proposedPickupTimeMs: NOW - 4 * 60 * 1000,
    donation: wide, nowMs: NOW });
  // ...beyond it is refused, as are window/deadline breaches.
  throwsValidation(() => validateRequestQuantityTime({
    requestedQuantity: 10,
    proposedPickupTimeMs: NOW - 6 * 60 * 1000,
    donation: wide, nowMs: NOW }),
    "invalid-argument", "in the past");
  throwsValidation(() => validateConfirmedPickupTime(
    NOW + 7 * HOUR, divisibleDonation, NOW),
    "invalid-argument", "outside the donor's pickup window");
  assert.equal(validateConfirmedPickupTime(
    NOW + 4 * HOUR, divisibleDonation, NOW), NOW + 4 * HOUR);
  // An expiry-closed listing cannot be (re)confirmed.
  throwsValidation(() => validateConfirmedPickupTime(
    NOW + HOUR, { ...divisibleDonation, expiredAtMs: NOW }, NOW),
    "failed-precondition", "has expired");
  // Approval of a non-divisible donation demands the whole lot,
  // even if the stored request quantity was tampered with.
  throwsValidation(() => validateApprovalAllocation({
    donation: wholeLot, allocatedQuantity: 0, requestedQuantity: 50,
    hasActiveAllocation: false, sameNgoHasActiveAllocation: false,
    nowMs: NOW }),
    "invalid-argument", "not divisible");
  // Self-request rejection (verified, already present).
  throwsValidation(() => validatePickupEligibility({
    role: "NGO", accountStatus: "active", emailVerified: true,
    ngoVerificationStatus: "verified",
    ngoUid: "same", donorUid: "same" }),
    "failed-precondition", "your own donation");
});

import {
  isPushWorthyType,
  planPushDelivery,
  buildPushPayload,
  pushCollapseKey,
  isInvalidTokenError,
  isStaleDeviceToken,
  planDeviceTokenCleanup,
  deviceTokenStaleMs,
  type PushNotificationDoc,
} from "../src/validation";

const pushDoc = (
  over: Partial<PushNotificationDoc> = {},
): PushNotificationDoc => ({
  recipientUid: "donor-1",
  recipientRole: null,
  actorUid: "ngo-1",
  type: "requestReceived",
  title: "New pickup request",
  body: "An NGO requested your donation.",
  relatedDonationId: "don-1",
  relatedRequestId: "req-1",
  ...over,
});
const user = (uid: string, role: string, accountStatus = "active") =>
  ({ uid, role, accountStatus });

test("phase9 push catalogue: known types only, unknown never pushed", () => {
  for (const type of [
    "requestReceived", "requestApproved", "requestRejected",
    "donationExpired", "verificationDecision", "accountStatusChanged",
  ]) {
    assert.equal(isPushWorthyType(type), true, type);
  }
  assert.equal(isPushWorthyType("ngoProfileChanged"), false);
  assert.equal(isPushWorthyType(""), false);
  assert.equal(isPushWorthyType(undefined), false);
  const plan = planPushDelivery(pushDoc({ type: "madeUp" }),
    [user("donor-1", "Donor")]);
  assert.deepEqual(plan, { recipientUids: [], skipReason: "unknown-type" });
});

test("phase9 recipient resolution: direct, suspended, actor, missing", () => {
  assert.deepEqual(
    planPushDelivery(pushDoc(), [user("donor-1", "Donor")]).recipientUids,
    ["donor-1"]);
  // Suspended recipient: ordinary events do not push...
  assert.equal(
    planPushDelivery(pushDoc(),
      [user("donor-1", "Donor", "suspended")]).skipReason,
    "recipient-not-active");
  // ...but the account outcome itself reaches them.
  assert.deepEqual(
    planPushDelivery(
      pushDoc({ type: "accountStatusChanged", actorUid: "admin-1" }),
      [user("donor-1", "Donor", "suspended")]).recipientUids,
    ["donor-1"]);
  assert.deepEqual(
    planPushDelivery(
      pushDoc({ type: "verificationDecision", recipientUid: "ngo-1",
        actorUid: "admin-1" }),
      [user("ngo-1", "NGO", "suspended")]).recipientUids,
    ["ngo-1"]);
  // The actor is never notified about their own action.
  assert.equal(
    planPushDelivery(pushDoc({ actorUid: "donor-1" }),
      [user("donor-1", "Donor")]).skipReason,
    "actor-is-recipient");
  assert.equal(
    planPushDelivery(pushDoc(), []).skipReason, "recipient-not-found");
  assert.equal(
    planPushDelivery(pushDoc({ recipientUid: null }),
      [user("donor-1", "Donor")]).skipReason,
    "no-recipient");
});

test("phase9 recipient resolution: Admin role means active admins only", () => {
  const doc = pushDoc({
    recipientUid: null, recipientRole: "Admin", type: "issueReported",
    actorUid: "ngo-1",
  });
  const plan = planPushDelivery(doc, [
    user("admin-1", "Admin"),
    user("admin-2", "Admin", "suspended"),
    user("donor-1", "Donor"),
    user("admin-1", "Admin"), // duplicate candidate row
  ]);
  assert.deepEqual(plan.recipientUids, ["admin-1"]);
  assert.equal(
    planPushDelivery(doc, [user("admin-2", "Admin", "suspended")])
      .skipReason,
    "no-active-admin");
});

test("phase9 payload: generic text, routing data only, collapse key", () => {
  const payload = buildPushPayload(pushDoc(), "ntf-9");
  assert.equal(payload.notification.title, "New pickup request");
  assert.deepEqual(payload.data, {
    type: "requestReceived",
    relatedDonationId: "don-1",
    relatedRequestId: "req-1",
    notificationId: "ntf-9",
  });
  assert.equal(payload.android.notification.channelId, "foodlink_default");
  assert.equal(payload.android.collapseKey, "requestReceived:req-1");
  assert.equal(payload.apns.headers["apns-collapse-id"],
    "requestReceived:req-1");
  // Same transition re-delivered collapses onto itself; a
  // different request does not.
  assert.equal(pushCollapseKey(pushDoc()), pushCollapseKey(pushDoc()));
  assert.notEqual(
    pushCollapseKey(pushDoc()),
    pushCollapseKey(pushDoc({ relatedRequestId: "req-2" })));
  // Oversized stored text is re-capped, never sent raw.
  const big = buildPushPayload(
    pushDoc({ title: "x".repeat(500), body: "y".repeat(5000) }), "n");
  assert.equal(big.notification.title.length, 200);
  assert.equal(big.notification.body.length, 1000);
});

test("phase9 token pruning: invalid errors, staleness, one-owner cleanup", () => {
  assert.equal(
    isInvalidTokenError("messaging/registration-token-not-registered"),
    true);
  assert.equal(
    isInvalidTokenError("messaging/invalid-registration-token"), true);
  assert.equal(isInvalidTokenError("messaging/internal-error"), false);
  assert.equal(isInvalidTokenError(undefined), false);

  const now = 1_800_000_000_000;
  assert.equal(isStaleDeviceToken(now - deviceTokenStaleMs - 1, now), true);
  assert.equal(isStaleDeviceToken(now - 1000, now), false);
  assert.equal(isStaleDeviceToken(null, now), true);

  // Same device, previous user + a duplicate: both go, the new
  // registration stays.
  assert.deepEqual(
    planDeviceTokenCleanup([
      { id: "new", uid: "user-b", token: "tok" },
      { id: "old-user", uid: "user-a", token: "tok" },
      { id: "duplicate", uid: "user-b", token: "tok" },
    ], "new"),
    ["old-user", "duplicate"]);
  assert.deepEqual(
    planDeviceTokenCleanup(
      [{ id: "only", uid: "user-a", token: "tok" }], "only"),
    []);
});

/* Production-release chunk B — claims mirroring, owner secret
 * gate, syncEmailVerified. */
import {
  buildCustomClaims,
  planSyncEmailVerified,
  requireOwnerUid,
} from "../src/validation";

test("claims mirror always writes all three keys, exact doc values", () => {
  // Registration (Donor): verificationStatus present but null.
  assert.deepEqual(
    buildCustomClaims({ role: "Donor", accountStatus: "active" }),
    { role: "Donor", accountStatus: "active",
      verificationStatus: null });
  // Registration (NGO): preserved/default verification state.
  assert.deepEqual(
    buildCustomClaims({ role: "NGO", accountStatus: "active",
      verificationStatus: "notSubmitted" }),
    { role: "NGO", accountStatus: "active",
      verificationStatus: "notSubmitted" });
  // provisionAdmin: Admin mirrors null even with a stray NGO
  // profile value (promoted NGO must not keep "verified").
  assert.deepEqual(
    buildCustomClaims({ role: "Admin", accountStatus: "active",
      verificationStatus: "verified" }),
    { role: "Admin", accountStatus: "active",
      verificationStatus: null });
  // NGO with missing/unrecognised profile value grants nothing.
  assert.deepEqual(
    buildCustomClaims({ role: "NGO", accountStatus: "active",
      verificationStatus: undefined }),
    { role: "NGO", accountStatus: "active",
      verificationStatus: "notSubmitted" });
  assert.equal(buildCustomClaims({ role: "NGO",
    accountStatus: "active", verificationStatus: "bogus" })
    .verificationStatus, "notSubmitted");
});

test("claims mirror: suspension/approval never drop other keys", () => {
  // setAccountStatus suspends a verified NGO: role + verification
  // survive, only accountStatus changes.
  assert.deepEqual(
    buildCustomClaims({ role: "NGO", accountStatus: "suspended",
      verificationStatus: "verified" }),
    { role: "NGO", accountStatus: "suspended",
      verificationStatus: "verified" });
  // Reactivation restores the exact verified-NGO triple storage
  // rules consume.
  assert.deepEqual(
    buildCustomClaims({ role: "NGO", accountStatus: "active",
      verificationStatus: "verified" }),
    { role: "NGO", accountStatus: "active",
      verificationStatus: "verified" });
  // reviewNGOVerification approves: role + accountStatus survive.
  assert.deepEqual(
    buildCustomClaims({ role: "NGO", accountStatus: "active",
      verificationStatus: "pending" }),
    { role: "NGO", accountStatus: "active",
      verificationStatus: "pending" });
  // Restrictive decision on a suspended NGO mirrors both facts.
  assert.deepEqual(
    buildCustomClaims({ role: "NGO", accountStatus: "suspended",
      verificationStatus: "rejected" }),
    { role: "NGO", accountStatus: "suspended",
      verificationStatus: "rejected" });
  // Corrupt role/status fails closed — no claim write at all.
  throwsValidation(() => buildCustomClaims(
    { role: "superuser", accountStatus: "active" }),
    "failed-precondition", "unrecognised role");
  throwsValidation(() => buildCustomClaims(
    { role: "Donor", accountStatus: "banned" }),
    "failed-precondition", "unrecognised status");
  throwsValidation(() => buildCustomClaims(
    { role: undefined, accountStatus: undefined }),
    "failed-precondition", "unrecognised role");
});

test("owner gate: unconfigured secret vs non-owner caller", () => {
  requireOwnerUid("owner-1", "owner-1");
  throwsValidation(() => requireOwnerUid("owner-1", undefined),
    "failed-precondition", "OWNER_UID is not configured");
  throwsValidation(() => requireOwnerUid("owner-1", ""),
    "failed-precondition", "OWNER_UID is not configured");
  throwsValidation(() => requireOwnerUid("admin-1", "owner-1"),
    "permission-denied", "Only the project owner");
  throwsValidation(() => requireOwnerUid(undefined, "owner-1"),
    "permission-denied", "Only the project owner");
});

test("syncEmailVerified plan: token UID + Auth value only", () => {
  assert.deepEqual(planSyncEmailVerified({
    callerUid: "user-1", profileExists: true,
    authEmailVerified: true }),
    { uid: "user-1", emailVerified: true });
  // Mirror follows Auth in both directions (revoked un-mirrors).
  assert.deepEqual(planSyncEmailVerified({
    callerUid: "user-1", profileExists: true,
    authEmailVerified: false }),
    { uid: "user-1", emailVerified: false });
  throwsValidation(() => planSyncEmailVerified({
    callerUid: undefined, profileExists: true,
    authEmailVerified: true }),
    "unauthenticated", "Sign in");
  throwsValidation(() => planSyncEmailVerified({
    callerUid: "user-1", profileExists: false,
    authEmailVerified: true }),
    "not-found", "Profile not found");
});
