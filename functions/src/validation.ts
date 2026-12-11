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
  if (i.accountStatus !== "active") {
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
  if (timeMs < nowMs) {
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
        i.beneficiaryCount < 0) {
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
  const note = validateReason(i.distributionNote ?? "",
    exception === "other" && !fullyDistributed);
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
