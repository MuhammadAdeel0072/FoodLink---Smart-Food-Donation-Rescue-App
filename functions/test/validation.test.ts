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
