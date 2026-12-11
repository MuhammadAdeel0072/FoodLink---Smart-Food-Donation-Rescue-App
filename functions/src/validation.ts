/**
 * Pure trusted-logic validation for the FoodLink Cloud Functions
 * (Phase 4, DEC-10 / DEC-06).
 *
 * This module is deliberately dependency-free — no firebase imports
 * — so its rules can be unit-tested with plain `node --test`
 * without a live project, the emulator, or credentials. The
 * handlers in `index.ts` call these functions and translate a
 * {@link ValidationError} into an `HttpsError` with the same code.
 *
 * The rules here mirror the in-app workflow guards exactly (same
 * transition table as `DonorState.reviewNgoVerification`, same
 * self/last-admin guards as `suspendUser`, same 300-character
 * reason limit as `DonorState.maxReasonLength`), so the server
 * enforces what the app already promises — a client that bypasses
 * the app and calls the Function directly gets the same refusals.
 *
 * PROVISIONAL (DEC-09 still pending): the Functions language
 * (TypeScript), Node runtime (20) and region (default,
 * us-central1) are the scaffold's defaults, not owner decisions.
 * Confirm DEC-09 before deploying; if the owner picks JavaScript
 * or a different runtime/region, only `package.json`, `tsconfig`
 * and the deploy command change — this module's rules do not.
 */

export type RequestedRole = "donor" | "ngo";
export type RoleLabel = "Donor" | "NGO" | "Admin";
export type AccountStatusValue = "active" | "suspended";
export type VerificationDecision = "verified" | "rejected" | "suspended";
export type VerificationState =
  | "notSubmitted"
  | "pending"
  | "verified"
  | "rejected"
  | "suspended";

/** Maximum length of a decision/suspension reason (app parity). */
export const maxReasonLength = 300;

/**
 * A rule violation. `code` uses the Cloud Functions `HttpsError`
 * code strings (`invalid-argument`, `failed-precondition`), so the
 * handler can forward it unchanged.
 */
export class ValidationError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.name = "ValidationError";
    this.code = code;
  }
}

function invalidArgument(message: string): ValidationError {
  return new ValidationError("invalid-argument", message);
}

function failedPrecondition(message: string): ValidationError {
  return new ValidationError("failed-precondition", message);
}

/**
 * Parses a role requested at registration. Only Donor and NGO can
 * register (SRS FR-01, FR-04): `admin` — or anything else — is
 * refused here, so no client path can create an Admin through
 * registration (DEC-06). Accepts either case; the stored label is
 * canonicalised by {@link canonicalRoleLabel}.
 */
export function parseRequestedRole(input: unknown): RequestedRole {
  if (typeof input !== "string") {
    throw invalidArgument("A role is required to complete registration.");
  }
  const role = input.trim().toLowerCase();
  if (role === "donor") return "donor";
  if (role === "ngo") return "ngo";
  throw invalidArgument(
    "Only Donor and NGO accounts can register. Administrator " +
      "accounts are provisioned by the project owner.",
  );
}

/** The stored role label for a requested role (DEC-10). */
export function canonicalRoleLabel(role: RequestedRole): RoleLabel {
  return role === "donor" ? "Donor" : "NGO";
}

/**
 * Whether an NGO verification decision is allowed from the current
 * state — the same transition table as the app's
 * `reviewNgoVerification` (SRS FR-23):
 * pending → verified / rejected; verified → suspended;
 * suspended → verified. Every other pair is refused.
 */
export function isValidVerificationTransition(
  from: VerificationState,
  to: VerificationDecision,
): boolean {
  switch (from) {
    case "pending":
      return to === "verified" || to === "rejected";
    case "verified":
      return to === "suspended";
    case "suspended":
      return to === "verified";
    default:
      return false;
  }
}

/**
 * Validates an NGO verification decision: the transition must be
 * allowed, and a rejection or suspension needs a reason
 * (BR-16). `reason` may be an empty string for an approval.
 */
export function validateVerificationDecision(
  from: VerificationState,
  to: VerificationDecision,
  reason: unknown,
): void {
  if (!isValidVerificationTransition(from, to)) {
    throw failedPrecondition(
      `A ${verificationLabel(from)} verification cannot be changed ` +
        `to ${verificationLabel(to)}.`,
    );
  }
  if (to === "rejected" || to === "suspended") {
    if (typeof reason !== "string" || reason.trim() === "") {
      throw invalidArgument("Please give a reason for this decision.");
    }
  }
  if (typeof reason === "string" && reason.length > maxReasonLength) {
    throw invalidArgument(
      `The reason must be ${maxReasonLength} characters or fewer.`,
    );
  }
}

function verificationLabel(state: VerificationState | VerificationDecision) {
  switch (state) {
    case "notSubmitted":
      return "draft";
    case "pending":
      return "pending review";
    default:
      return state;
  }
}

export interface AccountStatusChangeInput {
  /** UID of the account whose status changes. */
  targetUid: string;
  /** UID of the admin making the call. */
  callerUid: string;
  /** The target's current role label (`Donor`, `NGO`, `Admin`). */
  targetRole: string;
  /** The target's current account status. */
  targetStatus: AccountStatusValue;
  /** The status being requested. */
  newStatus: AccountStatusValue;
  /**
   * Number of OTHER active Admin accounts (excluding the target).
   * The caller counts them; 0 means the target is the only active
   * administrator.
   */
  activeAdminCount: number;
  /** The reason for the change (required, BR-16). */
  reason: unknown;
}

/**
 * Validates an account-status change (SRS FR-66): a reason is
 * required; an admin cannot suspend their own account; the only
 * active administrator cannot be suspended; only an active account
 * can be suspended and only a suspended account reactivated.
 */
export function validateAccountStatusChange(
  input: AccountStatusChangeInput,
): void {
  if (input.newStatus !== "active" && input.newStatus !== "suspended") {
    throw invalidArgument("Account status must be active or suspended.");
  }
  if (typeof input.reason !== "string" || input.reason.trim() === "") {
    throw invalidArgument("A reason is required to change account status.");
  }
  if (typeof input.reason === "string" && input.reason.length > maxReasonLength) {
    throw invalidArgument(
      `The reason must be ${maxReasonLength} characters or fewer.`,
    );
  }
  if (input.newStatus === "suspended") {
    if (input.targetUid === input.callerUid) {
      throw failedPrecondition("You cannot suspend your own account.");
    }
    if (input.targetRole === "Admin" && input.activeAdminCount <= 0) {
      throw failedPrecondition(
        "Cannot suspend the only administrator account.",
      );
    }
    if (input.targetStatus !== "active") {
      throw failedPrecondition("Only an active account can be suspended.");
    }
  } else {
    if (input.targetStatus !== "suspended") {
      throw failedPrecondition("Only a suspended account can be activated.");
    }
  }
}

/**
 * Whether [callerUid] is the project owner, by the configured owner
 * UID. The owner UID comes from the `OWNER_UID` environment
 * variable (see README); when it is unset no caller is the owner.
 */
export function isOwnerUid(
  callerUid: string | undefined,
  ownerUid: string | undefined,
): boolean {
  return !!callerUid && !!ownerUid && callerUid === ownerUid;
}
