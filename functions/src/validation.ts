/**
 * Pure trusted-logic validation for the FoodLink Cloud Functions
 * (Phases 4 + 6, DEC-10 / DEC-06 / DEC-03 / DEC-04 / DEC-12).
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
 * Runtime: Node 22 (`engines.node` in `package.json`; the locked
 * firebase-admin 14.6.0 requires >= 22 and the Node 20 runtime is
 * decommissioned). PROVISIONAL (DEC-09 still pending): the
 * Functions language (TypeScript) and region (us-central1,
 * centralised in one `setGlobalOptions` call in `index.ts` until
 * the Firestore/bucket location is confirmed in the Console) are
 * not final owner decisions. If the owner picks JavaScript or a
 * different region, only `package.json`, `tsconfig`, that one
 * options call and the deploy command change — this module's
 * rules do not.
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
/** Field caps mirroring firestore.rules boundedString limits. */
export const maxDisplayNameLength = 100;
export const maxOrganizationNameLength = 150;
export const maxPhoneLength = 32;
export const maxExactAddressLength = 500;
export const maxPickupInstructionsLength = 500;
export const maxDonorContactLength = 200;
export const maxNgoContactLength = 300;
export const maxDonationNameLength = 80;
export const maxDistributionNoteLength = 500;
export const maxExceptionReasonLength = 100;
export const maxBeneficiaryCount = 1_000_000;
/** Clock-skew tolerance for pickup times (rules validPickupInstant). */
export const pickupTimeToleranceMs = 5 * 60 * 1000;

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
): string {
  if (!isValidVerificationTransition(from, to)) {
    throw failedPrecondition(
      `A ${verificationLabel(from)} verification cannot be changed ` +
        `to ${verificationLabel(to)}.`,
    );
  }
  if (reason != null && typeof reason !== "string") {
    throw invalidArgument("Please give a reason for this decision.");
  }
  const text = typeof reason === "string" ? reason.trim() : "";
  if ((to === "rejected" || to === "suspended") && text === "") {
    throw invalidArgument("Please give a reason for this decision.");
  }
  if (text.length > maxReasonLength) {
    throw invalidArgument(
      `The reason must be ${maxReasonLength} characters or fewer.`,
    );
  }
  return text;
}

/** Strict verification-decision enum; anything else is refused. */
export function parseVerificationDecision(
  input: unknown): VerificationDecision {
  if (input === "verified" || input === "rejected" ||
      input === "suspended") {
    return input;
  }
  throw invalidArgument(
    "The decision must be verified, rejected or suspended.");
}

/**
 * The review target must actually be an NGO account. A restrictive
 * decision (rejected/suspended) may still be recorded against a
 * suspended NGO account; granting `verified` requires the account
 * itself to be active, so verification can never be (re)granted to
 * a suspended account behind the suspension's back.
 */
export function validateNgoReviewTarget(i: {
  role: unknown;
  accountStatus: unknown;
  decision: VerificationDecision;
}): void {
  if (i.role !== "NGO") {
    throw new ValidationError("failed-precondition",
      "This account is not an NGO account.");
  }
  if (i.decision === "verified" && i.accountStatus !== "active") {
    throw new ValidationError("failed-precondition",
      "A suspended NGO account cannot be verified. Reactivate " +
      "the account first.");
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
  targetStatus: string;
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
/** Strict account-status enum, parsed before any read/write that
 * could act on it — never coerced to a default. */
export function parseAccountStatus(input: unknown): AccountStatusValue {
  if (input === "active" || input === "suspended") return input;
  throw invalidArgument("Account status must be active or suspended.");
}

export function validateAccountStatusChange(
  input: AccountStatusChangeInput,
): void {
  if (input.newStatus !== "active" && input.newStatus !== "suspended") {
    throw invalidArgument("Account status must be active or suspended.");
  }
  if (input.targetStatus !== "active" &&
      input.targetStatus !== "suspended") {
    // A stored status outside the enum is corrupt (or a pre-fix
    // invalid write); fail closed rather than guessing a state.
    throw failedPrecondition(
      "This account has an unrecognised status and cannot be changed.");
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
 * UID. The owner UID comes from the `OWNER_UID` secret, bound to
 * `provisionAdmin` with `defineSecret` + `secrets: [...]` in
 * `index.ts` (2nd gen: `functions:secrets:set` alone never reaches
 * `process.env`); when it is unset no caller is the owner.
 */
export function isOwnerUid(
  callerUid: string | undefined,
  ownerUid: string | undefined,
): boolean {
  return !!callerUid && !!ownerUid && callerUid === ownerUid;
}

/**
 * Owner-only gate for `provisionAdmin`: an unconfigured secret is a
 * deployment fault (`failed-precondition`, fixable by the owner
 * setting the secret), a configured secret with any other caller
 * is `permission-denied`. The secret value itself is never echoed.
 */
export function requireOwnerUid(
  callerUid: string | undefined,
  configuredOwnerUid: string | undefined,
): void {
  if (!configuredOwnerUid) {
    throw new ValidationError("failed-precondition",
      "OWNER_UID is not configured for this project. Ask the " +
        "project owner to set it before provisioning administrators.");
  }
  if (!isOwnerUid(callerUid, configuredOwnerUid)) {
    throw new ValidationError("permission-denied",
      "Only the project owner can provision administrators.");
  }
}

/** Trimmed bounded text; `required` demands a non-empty value. */
export function validateBoundedText(
  value: unknown, label: string, maxLength: number,
  required: boolean): string {
  if (value != null && typeof value !== "string") {
    throw invalidArgument(`${label} is invalid.`);
  }
  const text = typeof value === "string" ? value.trim() : "";
  if (required && text === "") {
    throw invalidArgument(`${label} is required.`);
  }
  if (text.length > maxLength) {
    throw invalidArgument(
      `${label} must be ${maxLength} characters or fewer.`);
  }
  return text;
}

/**
 * Administrator authority (Phase 8). The trusted role document is
 * authoritative AND must be an ACTIVE Admin; the Auth user must
 * not be disabled; a custom claim that disagrees with the document
 * (stale Admin claim on a demoted/suspended account, or a non-Admin
 * claim on an Admin document) fails closed; a token issued before
 * the last revocation (tokensValidAfter) is refused. A missing
 * claim is tolerated only because the document + Auth checks above
 * already passed (claim mirror may lag a provision; DEC-10).
 */
export function validateAdminAuthority(i: {
  claimRole: unknown;
  documentRole: unknown;
  accountStatus: unknown;
  authDisabled: boolean;
  /** request.auth.token.auth_time, seconds; null when unknown. */
  tokenAuthTimeSec?: number | null;
  /** Auth tokensValidAfterTime in ms; null when never revoked. */
  tokensValidAfterMs?: number | null;
}): void {
  const denied = () => new ValidationError("permission-denied",
    "Only an administrator can perform this operation.");
  if (i.documentRole !== "Admin") throw denied();
  if (i.accountStatus !== "active") throw denied();
  if (i.authDisabled) throw denied();
  if (i.claimRole != null && i.claimRole !== "" &&
      i.claimRole !== "Admin") {
    throw denied();
  }
  if (i.tokensValidAfterMs != null && i.tokenAuthTimeSec != null &&
      i.tokenAuthTimeSec * 1000 < i.tokensValidAfterMs) {
    throw denied();
  }
}

export const donorTypes = [
  "Household", "Restaurant", "Bakery", "Supermarket",
] as const;

export interface RegistrationInput {
  displayName: string;
  phone: string;
  /** Enum value for Donor; "" for NGO (rules shell parity). */
  donorType: string;
}
/** Registration profile fields with rules-parity caps/enum. */
export function validateRegistrationInput(i: {
  role: RequestedRole;
  displayName: unknown;
  phone: unknown;
  donorType: unknown;
}): RegistrationInput {
  const displayName = validateBoundedText(
    i.displayName, "A name", maxDisplayNameLength, true);
  const phone = validateBoundedText(
    i.phone ?? "", "Phone number", maxPhoneLength, false);
  let donorType = "";
  if (i.donorType != null && i.donorType !== "") {
    if (typeof i.donorType !== "string" ||
        !(donorTypes as readonly string[]).includes(i.donorType.trim())) {
      throw invalidArgument("Choose a donor type from the list.");
    }
    donorType = i.donorType.trim();
  }
  if (i.role === "donor" && donorType === "") donorType = "Household";
  if (i.role === "ngo") donorType = "";
  return { displayName, phone, donorType };
}

export interface RegistrationPlan {
  accountStatus: AccountStatusValue;
  /** Preserved NGO verification state; null for Donor. */
  verificationStatus: VerificationState | null;
  /** Auth must be (kept) disabled + tokens revoked after the write. */
  enforceDisabled: boolean;
}
/**
 * Completing registration must never undo a prior moderation
 * state: a pre-suspended role-less account stays suspended (and
 * its Auth user stays / is made disabled), an existing NGO
 * verification state is preserved rather than reset, and a
 * disabled Auth account with no matching suspension fails closed.
 * An account that already holds a role is refused outright.
 */
export function planCompleteRegistration(i: {
  role: RequestedRole;
  existingRole: unknown;
  existingAccountStatus: unknown;
  existingVerificationStatus: unknown;
  authDisabled: boolean;
}): RegistrationPlan {
  if (typeof i.existingRole === "string" && i.existingRole !== "") {
    throw new ValidationError("already-exists",
      "This account already has a role.");
  }
  if (i.existingRole != null && typeof i.existingRole !== "string") {
    throw failedPrecondition("This account cannot complete registration.");
  }
  const status = i.existingAccountStatus;
  if (status != null && status !== "" && status !== "active" &&
      status !== "suspended") {
    throw failedPrecondition("This account cannot complete registration.");
  }
  const suspended = status === "suspended";
  if (i.authDisabled && !suspended) {
    throw new ValidationError("permission-denied",
      "This account is disabled and cannot complete registration.");
  }
  let verificationStatus: VerificationState | null = null;
  if (i.role === "ngo") {
    const v = i.existingVerificationStatus;
    if (v == null || v === "") {
      verificationStatus = "notSubmitted";
    } else if (v === "notSubmitted" || v === "pending" ||
        v === "verified" || v === "rejected" || v === "suspended") {
      verificationStatus = v;
    } else {
      throw failedPrecondition(
        "This account cannot complete registration.");
    }
  }
  return {
    accountStatus: suspended ? "suspended" : "active",
    verificationStatus,
    enforceDisabled: suspended,
  };
}

/** Admin-creation password: min 8, a letter and a number (parity
 * with the NGO password rule in the app validators). */
export function validateAdminPassword(password: unknown): string {
  if (typeof password !== "string" || password.length < 8 ||
      !/[A-Za-z]/.test(password) || !/[0-9]/.test(password)) {
    throw invalidArgument(
      "A password of at least 8 characters with a letter and a " +
      "number is required to create the administrator account.");
  }
  return password;
}

/**
 * Provisioning must not silently reactivate: a suspended or
 * Auth-disabled account is refused (reactivate it through the
 * audited account-status path first), and an existing account
 * keeps its original createdAt. Provisioning an account that is
 * already an active Admin is idempotent (`alreadyAdmin`): the
 * handler re-mirrors the claims (repair) but writes no duplicate
 * audit entry and changes nothing else. A suspended/disabled
 * Admin is still refused above — idempotence never reactivates.
 */
export function planProvisionAdmin(i: {
  created: boolean;
  existingRole?: unknown;
  existingAccountStatus: unknown;
  authDisabled: boolean;
}): { preserveCreatedAt: boolean; alreadyAdmin: boolean } {
  if (!i.created && i.authDisabled) {
    throw failedPrecondition(
      "This account is disabled. Reactivate it before making it " +
      "an administrator.");
  }
  if (!i.created && i.existingAccountStatus != null &&
      i.existingAccountStatus !== "" &&
      i.existingAccountStatus !== "active") {
    throw failedPrecondition(
      "This account is not active. Reactivate it before making " +
      "it an administrator.");
  }
  return {
    preserveCreatedAt: !i.created,
    alreadyAdmin: !i.created && i.existingRole === "Admin" &&
      i.existingAccountStatus === "active",
  };
}

/**
 * The full custom-claims mirror (DEC-10, storage-rules 2-doc fix).
 * Documents stay the source of truth; claims are a read-optimised
 * copy so `storage.rules` can authorise from the token alone
 * instead of reading `users/{uid}` + `ngoProfiles/{uid}` (which
 * exceeds the production cross-service document-read limit).
 *
 * `setCustomUserClaims` overwrites the WHOLE object, so every
 * trusted writer must write all three keys every time, computed
 * from the source documents — never a partial `{role}`-only write,
 * which would silently drop the other two.
 *
 * Exact keys/values (identical to the document values):
 * - `role`: "Donor" | "NGO" | "Admin"
 * - `accountStatus`: "active" | "suspended"
 * - `verificationStatus`: for NGOs one of "notSubmitted" |
 *   "pending" | "verified" | "rejected" | "suspended"; for Donor
 *   and Admin always `null` (key present, value null — even if a
 *   stray `ngoProfiles` document exists, e.g. an NGO promoted to
 *   Admin). A verified NGO in rules is therefore exactly
 *   role == "NGO" && accountStatus == "active" &&
 *   verificationStatus == "verified".
 *
 * An unrecognised role/accountStatus fails closed (no claim write
 * at all) rather than mirroring a corrupt value into the token.
 * An NGO whose profile verification value is missing/unrecognised
 * mirrors as "notSubmitted" — the registration default, which
 * grants nothing.
 */
export interface CustomClaims {
  role: RoleLabel;
  accountStatus: AccountStatusValue;
  verificationStatus: VerificationState | null;
}

export function buildCustomClaims(i: {
  role: unknown;
  accountStatus: unknown;
  verificationStatus?: unknown;
}): CustomClaims {
  if (i.role !== "Donor" && i.role !== "NGO" && i.role !== "Admin") {
    throw failedPrecondition(
      "This account has an unrecognised role and its claims " +
      "cannot be mirrored.");
  }
  if (i.accountStatus !== "active" && i.accountStatus !== "suspended") {
    throw failedPrecondition(
      "This account has an unrecognised status and its claims " +
      "cannot be mirrored.");
  }
  let verificationStatus: VerificationState | null = null;
  if (i.role === "NGO") {
    const v = i.verificationStatus;
    verificationStatus =
      v === "notSubmitted" || v === "pending" || v === "verified" ||
        v === "rejected" || v === "suspended"
        ? v
        : "notSubmitted";
  }
  return {
    role: i.role,
    accountStatus: i.accountStatus,
    verificationStatus,
  };
}

/**
 * `syncEmailVerified` plan: the UID comes from the Auth token
 * only and the value from the caller's Auth record only — no
 * client-supplied field is an input here, so none can be trusted
 * by construction. Unauthenticated → `unauthenticated`; no
 * `users/{uid}` profile yet (provisioning has not run) →
 * `not-found`. Otherwise the mirror is written to match Auth,
 * in either direction (a revoked verification un-mirrors too).
 */
export function planSyncEmailVerified(i: {
  callerUid: string | undefined;
  profileExists: boolean;
  authEmailVerified: boolean;
}): { uid: string; emailVerified: boolean } {
  if (!i.callerUid) {
    throw new ValidationError("unauthenticated",
      "Sign in to sync email verification.");
  }
  if (!i.profileExists) {
    throw new ValidationError("not-found",
      "Profile not found. Complete registration first.");
  }
  return { uid: i.callerUid, emailVerified: i.authEmailVerified === true };
}

/* ------------------------------------------------------------------ */
/* Phase 6 — pickup requests, allocation, collection, distribution.  */
/* Pure rules only: callers pass trusted values read server-side     */
/* (users/ngoProfiles docs, Auth emailVerified, donation/request     */
/* docs inside a transaction). Client-supplied role/status values    */
/* must never be passed here as authority.                           */
/* ------------------------------------------------------------------ */

export type RequestStatus =
  | "pending" | "approved" | "scheduled" | "collected" | "delivered"
  | "rejected" | "cancelled" | "expired" | "noShow" | "disputed";
export type DonationStatus =
  | "draft" | "available" | "partiallyReserved" | "reserved"
  | "partiallyCollected" | "collected" | "completed" | "expired"
  | "cancelled" | "underReview";

/** Allocation document status (Dart `PickupAllocationRecord.status`). */
export type AllocationStatus =
  | "active" | "collected" | "delivered" | "released" | "refused";
/** Handover proof method (Dart `HandoverMethod`); the stored map is
 * `{method, confirmedAt, confirmedById, reason}`. */
export type HandoverMethod = "pickupCode" | "donorConfirmed";
/** Dart `CollectionRejectionReason` values. */
export type CollectionRejectionReason =
  | "conditionMismatch" | "packagingConcern"
  | "temperatureStorage" | "other";
/** Dart `DistributionException` values. */
export type DistributionException =
  | "retained" | "spoiled" | "rejected" | "disposed" | "other";

/**
 * Event `fromStatus`/`toStatus` and `requestFromStatus`/
 * `requestToStatus` store the Dart human labels, not enum names
 * (the state layer writes `status.label`); "" when absent.
 */
export const donationStatusLabel: Record<DonationStatus, string> = {
  draft: "Draft", available: "Available",
  partiallyReserved: "Partially reserved", reserved: "Reserved",
  partiallyCollected: "Partially collected", collected: "Collected",
  completed: "Completed", expired: "Expired",
  cancelled: "Cancelled", underReview: "Under review",
};
export const requestStatusLabel: Record<RequestStatus, string> = {
  pending: "Pending", approved: "Approved", scheduled: "Scheduled",
  collected: "Collected", delivered: "Delivered",
  rejected: "Rejected", cancelled: "Cancelled", expired: "Expired",
  noShow: "No-show", disputed: "Disputed",
};
export const collectionRejectionLabel:
  Record<CollectionRejectionReason, string> = {
  conditionMismatch: "Condition did not match the listing",
  packagingConcern: "Packaging concern",
  temperatureStorage: "Temperature or storage concern",
  other: "Other issue",
};

/** Wrong pickup-code entries before the code locks (app parity). */
export const maxPickupCodeAttempts = 5;
export const pickupCodePattern = /^\d{6}$/;

const EPS = 1e-9;
function isFiniteNumber(v: unknown): v is number {
  return typeof v === "number" && Number.isFinite(v);
}
export function validateReason(reason: unknown, required: boolean): string {
  const text = typeof reason === "string" ? reason.trim() : "";
  if (required && text === "") {
    throw invalidArgument("Please give a reason.");
  }
  if (text.length > maxReasonLength) {
    throw invalidArgument(
      `The reason must be ${maxReasonLength} characters or fewer.`);
  }
  return text;
}

/** DEC-12 request transition table (mirrors the app exactly). */
export const requestTransitions: Record<RequestStatus, readonly RequestStatus[]> = {
  pending: ["approved", "rejected", "cancelled", "expired"],
  approved: ["scheduled", "cancelled", "noShow", "disputed", "expired"],
  scheduled: ["collected", "cancelled", "noShow", "disputed", "expired"],
  collected: ["delivered", "disputed"],
  delivered: [],
  rejected: [],
  cancelled: [],
  expired: [],
  noShow: ["scheduled", "cancelled", "disputed", "expired"],
  disputed: ["approved", "scheduled", "collected", "noShow", "cancelled"],
};
export function isValidRequestTransition(
  from: RequestStatus, to: RequestStatus): boolean {
  return (requestTransitions[from] ?? []).includes(to);
}
export function validateRequestTransition(
  from: RequestStatus, to: RequestStatus): void {
  if (!isValidRequestTransition(from, to)) {
    throw failedPrecondition(
      `A ${from} pickup request cannot become ${to}.`);
  }
}
/** Statuses holding an allocation. Pending holds nothing (BR-09). */
export function requestHoldsAllocation(status: RequestStatus): boolean {
  return ["approved", "scheduled", "collected", "delivered",
    "noShow", "disputed"].includes(status);
}
export function isTerminalRequestStatus(status: RequestStatus): boolean {
  return ["delivered", "rejected", "cancelled", "expired"].includes(status);
}

export interface PickupEligibilityInput {
  /** Trusted role label from users/{uid}. */
  role: string;
  accountStatus: string;
  /** From Firebase Auth, never the client or a client-written field. */
  emailVerified: boolean;
  /** Trusted ngoProfiles/{uid}.verificationStatus. */
  ngoVerificationStatus: string;
  ngoUid: string;
  donorUid: string;
  /** Auth disabled flag; a disabled NGO is never eligible. */
  authDisabled?: boolean;
}
/**
 * NGO pickup eligibility. Email verification and NGO verification
 * are separate gates: both are required, neither substitutes for
 * the other. Re-run at approval time with freshly read values —
 * an NGO verified at submit may be suspended before approval.
 */
export function validatePickupEligibility(i: PickupEligibilityInput): void {
  if (i.role !== "NGO") {
    throw new ValidationError("permission-denied",
      "Only an NGO account can request a pickup.");
  }
  if (i.accountStatus !== "active" || i.authDisabled) {
    throw new ValidationError("permission-denied",
      "This account is not active.");
  }
  if (!i.emailVerified) {
    throw failedPrecondition(
      "Verify your email address before requesting a pickup.");
  }
  if (i.ngoVerificationStatus !== "verified") {
    throw failedPrecondition(
      "Only a verified NGO can request a pickup.");
  }
  if (i.ngoUid === i.donorUid) {
    throw failedPrecondition("You cannot request your own donation.");
  }
}

export interface DonationWindow {
  status: DonationStatus;
  totalQuantity: number;
  divisible: boolean;
  /** total - allocated; caller derives it, never trusts a client. */
  remainingQuantity: number;
  pickupStartMs: number;
  pickupEndMs: number;
  safeUseDeadlineMs: number;
  /** Set once expiry has closed the listing; blocks new requests
   * even if the derived status is still partiallyCollected. */
  expiredAtMs?: number | null;
}
export function isDonationRequestable(status: DonationStatus): boolean {
  return status === "available" || status === "partiallyReserved" ||
    status === "partiallyCollected";
}
export function validateDonationRequestable(
  d: DonationWindow, nowMs: number): void {
  if (!isFiniteNumber(d.totalQuantity) || d.totalQuantity <= 0) {
    throw failedPrecondition("This donation has no quantity available.");
  }
  if (d.expiredAtMs != null) {
    throw failedPrecondition("This donation has expired.");
  }
  if (!isDonationRequestable(d.status)) {
    throw failedPrecondition(
      `A ${d.status} donation cannot accept pickup requests.`);
  }
  if (d.remainingQuantity <= EPS) {
    throw failedPrecondition("This donation is fully allocated.");
  }
  if (nowMs > d.safeUseDeadlineMs) {
    throw failedPrecondition("This donation has passed its safe-use deadline.");
  }
}

function validatePickupTime(
  timeMs: unknown, d: DonationWindow, nowMs: number, label: string): number {
  if (!isFiniteNumber(timeMs)) {
    throw invalidArgument(`A ${label} pickup time is required.`);
  }
  if (timeMs < nowMs - pickupTimeToleranceMs) {
    throw invalidArgument(`The ${label} pickup time is in the past.`);
  }
  if (timeMs < d.pickupStartMs || timeMs > d.pickupEndMs) {
    throw invalidArgument(
      `The ${label} pickup time is outside the donor's pickup window.`);
  }
  if (timeMs > d.safeUseDeadlineMs) {
    throw invalidArgument(
      `The ${label} pickup time is after the safe-use deadline.`);
  }
  return timeMs;
}

export interface RequestQuantityTimeInput {
  requestedQuantity: unknown;
  proposedPickupTimeMs: unknown;
  donation: DonationWindow;
  nowMs: number;
}
/**
 * Validates a new request's quantity and proposed time; returns the
 * effective quantity. Pending holds no quantity, so this only
 * checks the request is satisfiable from what remains now —
 * approval re-checks against the then-current allocation.
 * Non-divisible donations are whole-lot only.
 */
export function validateRequestQuantityTime(
  i: RequestQuantityTimeInput): { quantity: number; proposedPickupTimeMs: number } {
  validateDonationRequestable(i.donation, i.nowMs);
  const q = i.requestedQuantity;
  if (!isFiniteNumber(q) || q <= 0) {
    throw invalidArgument("Enter a quantity greater than zero.");
  }
  if (!i.donation.divisible) {
    if (Math.abs(q - i.donation.totalQuantity) > EPS) {
      throw invalidArgument(
        "This donation is not divisible; request the whole quantity.");
    }
  } else if (q > i.donation.remainingQuantity + EPS) {
    throw failedPrecondition(
      "The requested quantity is more than what remains available.");
  }
  const proposedPickupTimeMs = validatePickupTime(
    i.proposedPickupTimeMs, i.donation, i.nowMs, "proposed");
  return { quantity: q, proposedPickupTimeMs };
}

/** Donor confirming (scheduling) an approved pickup. */
export function validateConfirmedPickupTime(
  timeMs: unknown, d: DonationWindow, nowMs: number): number {
  if (d.expiredAtMs != null) {
    throw failedPrecondition("This donation has expired.");
  }
  if (nowMs > d.safeUseDeadlineMs) {
    throw failedPrecondition("This donation has passed its safe-use deadline.");
  }
  return validatePickupTime(timeMs, d, nowMs, "confirmed");
}

export interface ActiveLock {
  status: string;
  requestId: string;
}
/**
 * Duplicate guard for activePickupRequests/{donationId}_{ngoUid}.
 * Returns true for an idempotent replay (same requestId already
 * locked — the caller returns the existing request unchanged),
 * false when the lock is free/released. An active lock for a
 * different request is refused: one active request per NGO per
 * donation.
 */
export function checkActiveLock(
  existing: ActiveLock | null, requestId: string): boolean {
  if (!existing || existing.status !== "active") return false;
  if (existing.requestId === requestId) return true;
  throw new ValidationError("already-exists",
    "You already have an active pickup request for this donation.");
}

export interface ApprovalAllocationInput {
  donation: DonationWindow;
  /**
   * Currently allocated across all NGOs: committed active +
   * refused quantity (full lot for a non-divisible donation once
   * allocated) — the stored `allocatedQuantity`, NOT
   * reserved + collected.
   */
  allocatedQuantity: number;
  requestedQuantity: number;
  /** Another active allocation exists (any NGO). */
  hasActiveAllocation: boolean;
  /** This NGO already holds an active allocation on the donation. */
  sameNgoHasActiveAllocation: boolean;
  nowMs: number;
}
/**
 * Approval allocation; returns the allocation's reserved quantity
 * (always the requested quantity, as in the Dart allocation
 * record) and the delta to add to `allocatedQuantity` (the whole
 * lot for a non-divisible donation, else the requested quantity).
 * Non-divisible: any existing allocated quantity — including a
 * refused allocation, whose quantity stays committed — refuses
 * approval. Divisible: allocated after approval must not exceed
 * the total, and the same NGO may not hold two allocations.
 */
export function validateApprovalAllocation(
  i: ApprovalAllocationInput):
  { reservedQuantity: number; allocatedDelta: number } {
  validateDonationRequestable(i.donation, i.nowMs);
  if (!isFiniteNumber(i.requestedQuantity) || i.requestedQuantity <= 0) {
    throw invalidArgument("Enter a quantity greater than zero.");
  }
  if (i.sameNgoHasActiveAllocation) {
    throw failedPrecondition(
      "This NGO already has an allocation for this donation.");
  }
  if (i.requestedQuantity > i.donation.remainingQuantity + EPS) {
    throw failedPrecondition(
      "The requested quantity is more than what remains available.");
  }
  if (!i.donation.divisible) {
    if (Math.abs(i.requestedQuantity - i.donation.totalQuantity) > EPS) {
      throw invalidArgument(
        "This donation is not divisible; request the whole quantity.");
    }
    if (i.hasActiveAllocation || i.allocatedQuantity > EPS) {
      throw failedPrecondition(
        "This donation is already reserved by another pickup.");
    }
    return { reservedQuantity: i.requestedQuantity,
      allocatedDelta: i.donation.totalQuantity };
  }
  if (i.allocatedQuantity + i.requestedQuantity >
      i.donation.totalQuantity + EPS) {
    throw failedPrecondition(
      "The requested quantity is more than what remains available.");
  }
  return { reservedQuantity: i.requestedQuantity,
    allocatedDelta: i.requestedQuantity };
}

export interface DonationCounters {
  allocatedQuantity: number;
  reservedQuantity: number;
  collectedQuantity: number;
  remainingQuantity: number;
}
/**
 * Counter definitions (Dart planner `_expectedCounters`, docs/
 * firebase/pickup-requests.md):
 * - allocated = committed active + refused quantity (the full lot
 *   for a non-divisible donation once any allocation/refusal
 *   exists). Refused quantity and collection shortfall stay
 *   allocated; they are never re-offered.
 * - reserved = uncollected active allocation quantity.
 * - collected = recorded collected sum.
 * - remaining = total - allocated.
 * Allocated is therefore NOT reserved + collected. Callers move
 * the counters by transition (approve: allocated += delta,
 * reserved += requested; cancel/expire approved: both -= ;
 * refuse: reserved -= requested only; collect: reserved -=
 * requested, collected += collectedQuantity) and pass the result
 * here for validation + remaining derivation.
 */
export function deriveDonationCounters(
  totalQuantity: number, allocatedQuantity: number,
  reservedQuantity: number,
  collectedQuantity: number): DonationCounters {
  for (const [name, v] of [["total", totalQuantity],
    ["allocated", allocatedQuantity], ["reserved", reservedQuantity],
    ["collected", collectedQuantity]] as const) {
    if (!isFiniteNumber(v) || v < -EPS) {
      throw failedPrecondition(`Invalid ${name} quantity on this donation.`);
    }
  }
  const allocated = Math.max(0, allocatedQuantity);
  const reserved = Math.max(0, reservedQuantity);
  const collected = Math.max(0, collectedQuantity);
  if (allocated > totalQuantity + EPS) {
    throw failedPrecondition(
      "Allocated quantity exceeds the donation total.");
  }
  if (reserved > allocated + EPS || collected > allocated + EPS) {
    throw failedPrecondition(
      "This change would over-allocate the donation quantity.");
  }
  return {
    allocatedQuantity: allocated,
    reservedQuantity: reserved,
    collectedQuantity: collected,
    remainingQuantity: Math.max(0, totalQuantity - allocated),
  };
}

/**
 * Stored donation status from its counters (Dart planner
 * `_computedStatus` / state `computedDonationStatus`).
 * Draft/cancelled/completed/expired are preserved; underReview
 * only moves to expired. `allDelivered` means every non-released
 * allocation is delivered or refused with at least one delivered
 * (the only route to completed, and only once nothing remains
 * requestable — collected need not equal the total after a
 * shortfall). `justRefused` closes a fully-refused listing as
 * cancelled; `justCollected` covers a zero-quantity collection;
 * `expiring` closes uncollected quantity at the deadline while
 * collected work continues to distribution.
 */
export function deriveDonationStatus(i: {
  currentStatus: DonationStatus;
  totalQuantity: number;
  allocatedQuantity: number;
  reservedQuantity: number;
  collectedQuantity: number;
  allDelivered?: boolean;
  /** expiredAt already set: collection is closed even if
   * quantity remains, so a finished listing completes. */
  closedByExpiry?: boolean;
  justRefused?: boolean;
  justCollected?: boolean;
  expiring?: boolean;
}): DonationStatus {
  if (["draft", "cancelled", "completed", "expired"]
    .includes(i.currentStatus)) {
    return i.currentStatus;
  }
  if (i.currentStatus === "underReview") {
    return i.expiring ? "expired" : "underReview";
  }
  const c = deriveDonationCounters(i.totalQuantity,
    i.allocatedQuantity, i.reservedQuantity, i.collectedQuantity);
  const nothingLeft = c.reservedQuantity <= EPS &&
    c.remainingQuantity <= EPS;
  if (i.justRefused && nothingLeft && c.collectedQuantity <= EPS) {
    return "cancelled";
  }
  if (i.expiring) {
    if (c.collectedQuantity <= EPS && !i.justCollected) return "expired";
    if (c.reservedQuantity <= EPS) {
      return i.allDelivered ? "completed" : "collected";
    }
    return "partiallyCollected";
  }
  if (i.allDelivered && c.reservedQuantity <= EPS &&
      (c.remainingQuantity <= EPS || i.closedByExpiry) &&
      c.collectedQuantity > EPS) {
    return "completed";
  }
  if (c.collectedQuantity > EPS || i.justCollected) {
    return nothingLeft ? "collected" : "partiallyCollected";
  }
  if (c.reservedQuantity > EPS) {
    return c.remainingQuantity <= EPS ? "reserved" : "partiallyReserved";
  }
  return "available";
}

export type CollectionOutcome =
  | { ok: true; method: HandoverMethod }
  | { ok: false; failedCodeAttempts: number; codeLocked: boolean;
      message: string };

/**
 * Single source of truth for failed pickup-code attempts across
 * the two records that can carry them: the client-path
 * `pickupCodeAttempts.attemptCount` (NGO-written under rules) and
 * the Functions-path `pickupRequestPrivate.failedCodeAttempts`.
 * The effective count is the MAX of the two, so guesses spent on
 * one path can never be re-spent on the other; callers write the
 * same effective value back to both documents. A present but
 * malformed count fails closed as locked; an absent count is 0.
 * (Before collection every recorded attempt was a failure — a
 * success would have collected — so counting attempts as failures
 * is exact here.)
 */
export function effectiveFailedCodeAttempts(
  privateCount: unknown, attemptsDocCount: unknown): number {
  const read = (v: unknown): number => {
    if (v == null) return 0;
    if (typeof v !== "number" || !Number.isFinite(v) || v < 0) {
      return maxPickupCodeAttempts;
    }
    return Math.floor(v);
  };
  return Math.max(read(privateCount), read(attemptsDocCount));
}

/**
 * DEC-03 collection proof. Either the NGO presents the one-time
 * 6-digit code, or a donor-confirmed handover was already recorded
 * on the request (`handover: {method: "donorConfirmed",
 * confirmedAt, confirmedById: <donorUid>, reason}` — see
 * {@link isDonorConfirmedHandover}; never asserted by the
 * collecting client alone). A wrong code is an outcome, not an
 * exception, so the caller can persist the incremented attempt
 * count in the same transaction; after
 * {@link maxPickupCodeAttempts} failures the code locks and even
 * the correct code is refused (donor confirmation remains).
 * The code itself must never be written to events, notifications
 * or audit metadata by the caller.
 */
export function evaluateCollectionAttempt(i: {
  pickupCode?: unknown;
  expectedCode: string;
  failedCodeAttempts: number;
  donorConfirmedRecorded: boolean;
}): CollectionOutcome {
  if (i.donorConfirmedRecorded) {
    return { ok: true, method: "donorConfirmed" };
  }
  const attempts = isFiniteNumber(i.failedCodeAttempts)
    ? Math.max(0, Math.floor(i.failedCodeAttempts)) : 0;
  if (attempts >= maxPickupCodeAttempts) {
    return { ok: false, failedCodeAttempts: attempts, codeLocked: true,
      message: "The pickup code is locked after too many attempts. " +
        "Ask the donor to confirm the handover instead." };
  }
  const code = typeof i.pickupCode === "string" ? i.pickupCode.trim() : "";
  if (!pickupCodePattern.test(code)) {
    throw invalidArgument("Enter the 6-digit pickup code.");
  }
  if (!pickupCodePattern.test(i.expectedCode)) {
    throw failedPrecondition(
      "No pickup code has been issued for this pickup yet.");
  }
  if (code !== i.expectedCode) {
    const next = attempts + 1;
    return { ok: false, failedCodeAttempts: next,
      codeLocked: next >= maxPickupCodeAttempts,
      message: next >= maxPickupCodeAttempts
        ? "Incorrect pickup code. The code is now locked; ask the " +
          "donor to confirm the handover instead."
        : "Incorrect pickup code." };
  }
  return { ok: true, method: "pickupCode" };
}

/**
 * Whether a stored `handover` map is a valid donor-confirmed
 * handover by this donation's donor (Dart planner
 * `_validateHandover`): method `donorConfirmed`, `confirmedById`
 * naming the donor, and a non-empty reason. Anything else —
 * including a map the collecting NGO wrote for itself — is not
 * collection proof.
 */
export function isDonorConfirmedHandover(
  handover: unknown, donorUid: string): boolean {
  if (!handover || typeof handover !== "object") return false;
  const h = handover as Record<string, unknown>;
  return h.method === "donorConfirmed" &&
    h.confirmedById === donorUid &&
    typeof h.reason === "string" && h.reason.trim() !== "";
}

/**
 * Refusing unsafe food at a scheduled pickup (FR-49): the request
 * becomes cancelled with a `collectionRejection` map
 * `{reason, recordedAt, note}` and collected quantity 0; the
 * refused quantity stays allocated. `other` needs a note.
 * Returns the stored enum, the note, and the request `reason`
 * text the Dart state layer records.
 */
export function validateCollectionRefusal(
  reason: unknown, note: unknown): {
  reason: CollectionRejectionReason; note: string; decisionReason: string;
} {
  const reasons: readonly string[] = ["conditionMismatch",
    "packagingConcern", "temperatureStorage", "other"];
  if (typeof reason !== "string" || !reasons.includes(reason)) {
    throw invalidArgument(
      "Choose why the food was not accepted at collection.");
  }
  const text = validateReason(note ?? "", reason === "other");
  const label = collectionRejectionLabel[
    reason as CollectionRejectionReason];
  const refusal = text === "" ? label : `${label}: ${text}`;
  if (`Not accepted at collection: ${refusal}`.length >
      maxReasonLength) {
    throw invalidArgument(
      `The reason must be ${maxReasonLength} characters or fewer.`);
  }
  return { reason: reason as CollectionRejectionReason, note: text,
    decisionReason: `Not accepted at collection: ${refusal}` };
}

export function validateCollectionQuantity(
  collectedQuantity: unknown, reservedQuantity: number): number {
  if (!isFiniteNumber(collectedQuantity) || collectedQuantity < 0) {
    throw invalidArgument("Enter the collected quantity.");
  }
  if (collectedQuantity > reservedQuantity + EPS) {
    throw invalidArgument(
      "Collected quantity cannot exceed the reserved quantity.");
  }
  return collectedQuantity;
}

export interface DistributionInput {
  status: RequestStatus;
  collectedQuantity: number;
  distributedQuantity: unknown;
  /** Optional aggregate; null when not recorded. */
  beneficiaryCount?: unknown;
  distributionNote?: unknown;
  /** Dart `DistributionException` name; required on a shortfall. */
  distributionException?: unknown;
  /** Defaults to collected - distributed when omitted. */
  remainingAfterDistribution?: unknown;
}
/**
 * Distribution record for a collected request (Dart planner
 * deliver validation + state `markRequestDelivered`). Distributed
 * may be less than collected only with a `distributionException`
 * (and a note when the exception is `other`); distributed +
 * remaining must not exceed collected. A fully distributed
 * pickup stores a null exception.
 */
export function validateDistribution(i: DistributionInput): {
  distributedQuantity: number;
  beneficiaryCount: number | null;
  remainingAfterDistribution: number;
  distributionNote: string;
  distributionException: DistributionException | null;
} {
  validateRequestTransition(i.status, "delivered");
  const distributed = i.distributedQuantity;
  if (!isFiniteNumber(distributed) || distributed < 0) {
    throw invalidArgument("Enter the distributed quantity.");
  }
  if (distributed > i.collectedQuantity + EPS) {
    throw invalidArgument(
      "Distributed quantity cannot exceed the collected quantity.");
  }
  let beneficiaries: number | null = null;
  if (i.beneficiaryCount != null) {
    if (!isFiniteNumber(i.beneficiaryCount) ||
        !Number.isInteger(i.beneficiaryCount) ||
        i.beneficiaryCount < 0 ||
        i.beneficiaryCount > maxBeneficiaryCount) {
      throw invalidArgument("Enter the number of beneficiaries.");
    }
    beneficiaries = i.beneficiaryCount;
  }
  const remaining = i.remainingAfterDistribution == null
    ? Math.max(0, i.collectedQuantity - distributed)
    : i.remainingAfterDistribution;
  if (!isFiniteNumber(remaining) || remaining < 0) {
    throw invalidArgument("Remaining quantity cannot be negative.");
  }
  if (distributed + remaining > i.collectedQuantity + EPS) {
    throw invalidArgument(
      "Distributed and remaining quantities together cannot be " +
      "more than the collected quantity.");
  }
  const exceptions: readonly string[] =
    ["retained", "spoiled", "rejected", "disposed", "other"];
  let exception: DistributionException | null = null;
  if (i.distributionException != null &&
      i.distributionException !== "") {
    if (typeof i.distributionException === "string" &&
        i.distributionException.trim().length >
          maxExceptionReasonLength) {
      throw invalidArgument(
        `The exception reason must be ${maxExceptionReasonLength} ` +
        "characters or fewer.");
    }
    if (typeof i.distributionException !== "string" ||
        !exceptions.includes(i.distributionException)) {
      throw invalidArgument(
        "Choose why the food was not fully distributed.");
    }
    exception = i.distributionException as DistributionException;
  }
  const fullyDistributed =
    distributed >= i.collectedQuantity - EPS;
  if (!fullyDistributed && exception === null) {
    throw invalidArgument(
      "Please choose why the food was not fully distributed.");
  }
  if (exception === "other" && !fullyDistributed &&
      (typeof i.distributionNote !== "string" ||
        i.distributionNote.trim() === "")) {
    throw invalidArgument("Please give a reason.");
  }
  const note = validateBoundedText(i.distributionNote ?? "",
    "Distribution note", maxDistributionNoteLength, false);
  return { distributedQuantity: distributed,
    beneficiaryCount: beneficiaries,
    remainingAfterDistribution: remaining, distributionNote: note,
    distributionException: fullyDistributed ? null : exception };
}

export interface CancelInput {
  status: RequestStatus;
  /** Trusted role label of the caller. */
  actorRole: string;
  /** Caller is this request's donor or NGO. */
  isParticipant: boolean;
  isRequestingNgo: boolean;
  reason: unknown;
  nowMs: number;
  /** Confirmed (or proposed) pickup time; null if none recorded. */
  scheduledPickupTimeMs: number | null;
}
/**
 * DEC-04 cancellation. Pending: only the requesting NGO withdraws.
 * Approved/scheduled/no-show: either participant, mandatory
 * reason, strictly before the scheduled pickup time — at/after it
 * the pickup must be completed, reported or expire. Admins are
 * monitoring-only for the pickup workflow and can never cancel a
 * request through this path (moderation/dispute decisions are
 * separate).
 */
export function validateCancelPickup(i: CancelInput): { reason: string } {
  if (i.actorRole === "Admin") {
    throw new ValidationError("permission-denied",
      "Administrators cannot cancel pickup requests.");
  }
  if (i.status === "disputed") {
    throw failedPrecondition(
      "A disputed pickup is resolved by an administrator decision, " +
      "not cancelled by a participant.");
  }
  validateRequestTransition(i.status, "cancelled");
  if (i.status === "pending") {
    if (!i.isRequestingNgo) {
      throw new ValidationError("permission-denied",
        "Only the requesting NGO can withdraw a pending request.");
    }
    return { reason: validateReason(i.reason ?? "", false) };
  }
  if (!i.isParticipant) {
    throw new ValidationError("permission-denied",
      "Only the donor or the NGO on this pickup can cancel it.");
  }
  const reason = validateReason(i.reason, true);
  if (i.scheduledPickupTimeMs !== null &&
      i.nowMs >= i.scheduledPickupTimeMs) {
    throw failedPrecondition(
      "This pickup can no longer be cancelled; its scheduled time " +
      "has passed.");
  }
  return { reason };
}

/** DEC-04: uncollected work expires once the deadline has passed. */
export function isRequestExpirable(
  status: RequestStatus, nowMs: number, safeUseDeadlineMs: number): boolean {
  return ["pending", "approved", "scheduled", "noShow"].includes(status) &&
    nowMs > safeUseDeadlineMs;
}
export function isDonationExpirable(
  status: DonationStatus, nowMs: number, safeUseDeadlineMs: number): boolean {
  return ["available", "partiallyReserved", "reserved",
    "partiallyCollected", "underReview"].includes(status) &&
    nowMs > safeUseDeadlineMs;
}
export function validateExpiryEligibility(
  status: DonationStatus, nowMs: number, safeUseDeadlineMs: number): void {
  if (nowMs <= safeUseDeadlineMs) {
    throw failedPrecondition(
      "This donation has not passed its safe-use deadline.");
  }
  if (!isDonationExpirable(status, nowMs, safeUseDeadlineMs)) {
    throw failedPrecondition(`A ${status} donation cannot expire.`);
  }
}

/** Private pickup details with rules-parity caps (donationPrivate). */
export function validatePickupPrivateDetails(i: {
  exactAddress: unknown;
  pickupInstructions: unknown;
  donorContact: unknown;
}): { exactAddress: string; pickupInstructions: string;
       donorContact: string } {
  const pickupInstructions = validateBoundedText(
    i.pickupInstructions, "Pickup instructions",
    maxPickupInstructionsLength, true);
  const exactAddress = validateBoundedText(
    i.exactAddress, "Pickup address", maxExactAddressLength, true);
  const donorContact = validateBoundedText(
    i.donorContact ?? "", "Donor contact", maxDonorContactLength,
    false);
  return { exactAddress, pickupInstructions, donorContact };
}

/** Donation statuses the expiry sweep may close (query filter). */
export const expirableDonationStatuses: readonly DonationStatus[] = [
  "available", "partiallyReserved", "reserved",
  "partiallyCollected", "underReview",
];
/** Requests expired per transaction: each writes at most 7
 * documents, so 50 stays well under Firestore's 500-write cap. */
export const expiryChunkSize = 50;
/** Donations read per sweep page / pages per run (bounded work;
 * oldest deadlines first, the next run continues). */
export const expiryPageSize = 100;
export const expiryMaxPages = 10;

/** Splits `items` into sequential chunks of at most `size`. */
export function chunkArray<T>(items: readonly T[], size: number): T[][] {
  if (!Number.isInteger(size) || size <= 0) {
    throw invalidArgument("Chunk size must be a positive integer.");
  }
  const chunks: T[][] = [];
  for (let at = 0; at < items.length; at += size) {
    chunks.push(items.slice(at, at + size));
  }
  return chunks;
}

/* ------------------------------------------------------------------ */
/* Phase 9 — push notifications (FR-56).                              */
/*                                                                    */
/* One event source: the in-app `notifications/{id}` document the   */
/* workflow already writes. Trusted delivery triggers on that       */
/* document, so push and in-app can never diverge, and no client    */
/* can name a recipient or send anything. Pure planning lives here; */
/* the trigger/sender wiring is in index.ts (source only, not       */
/* deployed — DEC-05/DEC-09).                                       */
/* ------------------------------------------------------------------ */

/**
 * Every notification type the workflow writes, mirrored in Dart
 * (`pushNotificationTypes` in push_notification_service.dart).
 * An unknown type is never pushed.
 */
export const pushNotificationTypes: ReadonlySet<string> = new Set([
  "requestReceived", "requestApproved", "requestRejected",
  "requestCancelled", "rescheduleProposed", "pickupCancelled",
  "pickupExpired", "handoverConfirmed", "collectionRefused",
  "noShowReported",
  "donationUpdated", "donationCancelled", "donationCollected",
  "donationDelivered", "donationExpired", "donationHidden",
  "donationRemoved", "donationRestored",
  "verificationSubmitted", "verificationDecision",
  "accountStatusChanged",
  "disputeOpened", "disputeResolved", "issueReported",
  "issueUpdated",
]);

export function isPushWorthyType(type: unknown): boolean {
  return typeof type === "string" && pushNotificationTypes.has(type);
}

/** Android channel created in MainActivity + manifest meta-data. */
export const pushAndroidChannelId = "foodlink_default";

/** A token untouched for this long is pruned by trusted logic. */
export const deviceTokenStaleMs = 270 * 24 * 60 * 60 * 1000;

export interface PushNotificationDoc {
  recipientUid: string | null;
  recipientRole: string | null;
  actorUid: string | null;
  type: string;
  title: string;
  body: string;
  relatedDonationId: string;
  relatedRequestId: string;
}

export interface PushRecipientUser {
  uid: string;
  role: string;
  accountStatus: string;
}

export interface PushDeliveryPlan {
  /** UIDs whose device tokens should receive the push. */
  recipientUids: string[];
  /** Why nobody is notified, when recipientUids is empty. */
  skipReason: string | null;
}

/**
 * Resolves who receives a push for one in-app notification.
 *
 * - Unknown type: skipped (never push what the catalogue does not
 *   name).
 * - Direct recipient: that user only, and only while their trusted
 *   account is active — except account/verification outcomes,
 *   which the user must learn about even when suspended
 *   (`accountStatusChanged`, `verificationDecision`).
 * - Admin-role notification: every active Admin (the caller
 *   supplies the candidate set from the trusted users collection;
 *   this function filters, it never trusts a client list).
 * - The actor is never notified about their own action.
 */
export function planPushDelivery(
  doc: PushNotificationDoc,
  candidates: readonly PushRecipientUser[],
): PushDeliveryPlan {
  if (!isPushWorthyType(doc.type)) {
    return { recipientUids: [], skipReason: "unknown-type" };
  }
  const suspendedMayReceive =
    doc.type === "accountStatusChanged" ||
    doc.type === "verificationDecision";
  const eligible = (u: PushRecipientUser): boolean =>
    u.uid !== doc.actorUid &&
    (u.accountStatus === "active" || suspendedMayReceive);
  if (doc.recipientRole === "Admin") {
    const uids = candidates
      .filter((u) => u.role === "Admin" && eligible(u))
      .map((u) => u.uid);
    return {
      recipientUids: [...new Set(uids)],
      skipReason: uids.length === 0 ? "no-active-admin" : null,
    };
  }
  if (!doc.recipientUid) {
    return { recipientUids: [], skipReason: "no-recipient" };
  }
  const recipient = candidates.find((u) => u.uid === doc.recipientUid);
  if (!recipient) {
    return { recipientUids: [], skipReason: "recipient-not-found" };
  }
  if (!eligible(recipient)) {
    return {
      recipientUids: [],
      skipReason: recipient.uid === doc.actorUid
        ? "actor-is-recipient"
        : "recipient-not-active",
    };
  }
  return { recipientUids: [recipient.uid], skipReason: null };
}

/**
 * Collapse identity for one event: a re-delivery or a rapid repeat
 * of the same transition replaces the previous notification on the
 * device instead of stacking duplicates. Delivery itself is
 * idempotent per notification document via the
 * `pushDeliveries/{notificationId}` claim (index.ts).
 */
export function pushCollapseKey(doc: PushNotificationDoc): string {
  const entity = doc.relatedRequestId || doc.relatedDonationId || "account";
  return `${doc.type}:${entity}`.slice(0, 128);
}

export interface PushPayload {
  notification: { title: string; body: string };
  data: Record<string, string>;
  android: {
    collapseKey: string;
    notification: { channelId: string; tag: string };
  };
  apns: { headers: Record<string, string> };
}

/**
 * Builds the FCM payload. Title/body are the in-app record's
 * generic text (FR-59: never an address, phone or pickup code);
 * data carries routing fields only. Lengths are re-capped here so
 * a malformed document cannot produce an oversized payload.
 */
export function buildPushPayload(
  doc: PushNotificationDoc,
  notificationId: string,
): PushPayload {
  const collapseKey = pushCollapseKey(doc);
  return {
    notification: {
      title: (doc.title || "FoodLink update").slice(0, 200),
      body: (doc.body || "").slice(0, 1000),
    },
    data: {
      type: doc.type,
      relatedDonationId: doc.relatedDonationId || "",
      relatedRequestId: doc.relatedRequestId || "",
      notificationId,
    },
    android: {
      collapseKey,
      notification: { channelId: pushAndroidChannelId, tag: collapseKey },
    },
    apns: { headers: { "apns-collapse-id": collapseKey } },
  };
}

/** FCM errors that mean the token is dead and must be pruned. */
export function isInvalidTokenError(code: unknown): boolean {
  return code === "messaging/registration-token-not-registered" ||
    code === "messaging/invalid-registration-token" ||
    code === "messaging/invalid-argument";
}

export function isStaleDeviceToken(
  updatedAtMs: number | null,
  nowMs: number,
): boolean {
  if (updatedAtMs === null || !Number.isFinite(updatedAtMs)) return true;
  return nowMs - updatedAtMs > deviceTokenStaleMs;
}

export interface DeviceTokenDocRef {
  id: string;
  uid: string;
  token: string;
}

/**
 * When a device token is (re)registered, every other document
 * holding the same token — a previous user on this device, or a
 * duplicate from a registration race — is deleted by trusted
 * logic, so a device only ever receives the current user's
 * pushes. Returns the document IDs to delete.
 */
export function planDeviceTokenCleanup(
  docsWithSameToken: readonly DeviceTokenDocRef[],
  keepDocId: string,
): string[] {
  return docsWithSameToken
    .filter((d) => d.id !== keepDocId)
    .map((d) => d.id);
}
