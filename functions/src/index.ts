/**
 * FoodLink trusted Cloud Functions (Phase 4, DEC-10 / DEC-06).
 *
 * These are the ONLY writers of the trusted fields. Clients can
 * never write `users/{uid}.role`, `accountStatus`, `emailVerified`
 * or `ngoProfiles/{uid}.verificationStatus` — `firestore.rules`
 * denies it, and the app has no API for it. Everything below runs
 * with the Admin SDK, which bypasses the rules, and re-checks the
 * caller's authority from the custom claim or the role document
 * (both trusted reads — never a role the client supplies).
 *
 * Functions:
 * - `completeRegistration` — a new user claims their role (Donor
 *   or NGO only) after sign-up; writes the profile documents with
 *   the server-set role and mirrors it into custom claims.
 * - `reviewNGOVerification` — an admin decides an NGO verification.
 * - `setAccountStatus` — an admin suspends or reactivates an
 *   account (disables the Auth user and revokes tokens on
 *   suspension).
 * - `provisionAdmin` — the project owner only: creates or promotes
 *   an administrator account.
 * Phase 6 adds the pickup workflow: `submitPickupRequest`,
 * `decidePickupRequest`, `confirmPickup`, `cancelPickupRequest`,
 * `confirmHandover`, `confirmCollection`, `refuseCollection`,
 * `recordDistribution` (callable) and `expireDonations`
 * (scheduled, every 15 minutes). See README. Document shapes
 * follow the Dart Phase 6 schema exactly (docs/firebase/
 * pickup-requests.md): request `reason` (not decisionReason),
 * handover `{method: "donorConfirmed"|"pickupCode", confirmedAt,
 * confirmedById, reason}`, allocation statuses
 * active|collected|delivered|released|refused, and counters
 * allocated = committed active + refused, reserved = uncollected
 * active, collected = recorded collected sum,
 * remaining = total - allocated.
 *
 * NOT DEPLOYED. Deploying needs Blaze billing (DEC-05) and the
 * owner's explicit approval. See README.md for the deploy steps,
 * including the `OWNER_UID` secret `provisionAdmin` requires.
 *
 * PROVISIONAL (DEC-09 still pending): TypeScript, Node 20 and the
 * default region (us-central1) are the scaffold's defaults, not
 * owner decisions. Confirm DEC-09 before deploying.
 */

import { createHash, randomInt } from "node:crypto";
import { initializeApp } from "firebase-admin/app";
import { getAuth, type UserRecord } from "firebase-admin/auth";
import {
  getFirestore,
  FieldValue,
  Timestamp,
  type DocumentReference,
  type Transaction,
} from "firebase-admin/firestore";
import {
  onCall,
  HttpsError,
  type FunctionsErrorCode,
} from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import {
  parseRequestedRole,
  canonicalRoleLabel,
  validateVerificationDecision,
  validateAccountStatusChange,
  isOwnerUid,
  ValidationError,
  checkActiveLock,
  deriveDonationCounters,
  deriveDonationStatus,
  evaluateCollectionAttempt,
  isDonationExpirable,
  isRequestExpirable,
  validateApprovalAllocation,
  validateCancelPickup,
  validateCollectionQuantity,
  validateConfirmedPickupTime,
  validateDistribution,
  validatePickupEligibility,
  validateReason,
  validateRequestQuantityTime,
  validateRequestTransition,
  isDonorConfirmedHandover,
  validateCollectionRefusal,
  donationStatusLabel,
  requestStatusLabel,
  type DonationStatus,
  type DonationWindow,
  type RequestStatus,
  type VerificationState,
  type VerificationDecision,
} from "./validation";

initializeApp();

const db = getFirestore();
const auth = getAuth();

/** Translates a rule violation into the matching client error. */
function toHttpsError(error: unknown): HttpsError {
  if (error instanceof ValidationError) {
    return new HttpsError(error.code as FunctionsErrorCode, error.message);
  }
  if (error instanceof HttpsError) return error;
  return new HttpsError(
    "internal",
    "The operation could not be completed. Please try again.",
  );
}

/** Runs a handler body with rule violations translated. */
async function guard<T>(fn: () => Promise<T>): Promise<T> {
  try {
    return await fn();
  } catch (error) {
    throw toHttpsError(error);
  }
}

/**
 * Requires the caller to be an administrator. The mirrored custom
 * claim is checked first; the role document is the fallback (an
 * admin provisioned before the mirror existed, or whose token
 * predates the claim, is still an admin — the document is the
 * source of truth, DEC-10).
 */
async function requireAdmin(uid: string): Promise<void> {
  const user = await auth.getUser(uid);
  const claims = (user.customClaims ?? {}) as Record<string, unknown>;
  if (claims.role === "Admin") return;
  const doc = await db.collection("users").doc(uid).get();
  if (doc.data()?.role === "Admin") return;
  throw new HttpsError(
    "permission-denied",
    "Only an administrator can perform this operation.",
  );
}

function requiredString(value: unknown, message: string): string {
  if (typeof value !== "string" || value.trim() === "") {
    throw new ValidationError("invalid-argument", message);
  }
  return value.trim();
}

/**
 * Completes a registration: the signed-in user claims their role
 * (Donor or NGO only) and the server creates their profile
 * documents with that role, then mirrors it into custom claims.
 *
 * Called by the app once, right after `createUserWithEmailAndPassword`.
 * Idempotent in the safe direction: an account that already has a
 * role gets `already-exists` — this path can never change a role,
 * promote to Admin, or re-run for a different role.
 */
export const completeRegistration = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in to complete registration.",
      );
    }
    const uid = request.auth.uid;
    const data = (request.data ?? {}) as Record<string, unknown>;
    const requested = parseRequestedRole(data.role);
    const label = canonicalRoleLabel(requested);
    const displayName = requiredString(
      data.displayName,
      "A name is required to complete registration.",
    );
    const phone = typeof data.phone === "string" ? data.phone.trim() : "";
    const donorType =
      typeof data.donorType === "string" && data.donorType.trim() !== ""
        ? data.donorType.trim()
        : "Household";

    const userRef = db.collection("users").doc(uid);
    const ngoRef = db.collection("ngoProfiles").doc(uid);
    const now = FieldValue.serverTimestamp();
    const fbUser = await auth.getUser(uid);

    await db.runTransaction(async (tx) => {
      const existing = await tx.get(userRef);
      const existingRole = existing.data()?.role;
      if (typeof existingRole === "string" && existingRole !== "") {
        throw new HttpsError(
          "already-exists",
          "This account already has a role.",
        );
      }
      tx.set(
        userRef,
        {
          displayName,
          phone,
          email: fbUser.email ?? "",
          role: label,
          accountStatus: "active",
          emailVerified: fbUser.emailVerified,
          donorType,
          createdAt: now,
          updatedAt: now,
        },
        { merge: true },
      );
      if (requested === "ngo") {
        tx.set(
          ngoRef,
          {
            organizationName: displayName,
            phone,
            verificationStatus: "notSubmitted",
            createdAt: now,
            updatedAt: now,
          },
          { merge: true },
        );
      }
      tx.set(db.collection("auditLogs").doc(), {
        actorUid: uid,
        actorRole: label,
        action: "accountRegistered",
        entityType: "user",
        entityId: uid,
        timestamp: now,
        reason: "",
        metadata: {},
      });
    });

    // Outside the transaction: if this fails after the documents
    // committed, the role is still authoritative in the document
    // (the client and requireAdmin both read it), and the claim is
    // repaired by the next role write.
    await auth.setCustomUserClaims(uid, { role: label });
    return { uid, role: label };
  });
});

/**
 * Administrator decision on an NGO's verification (SRS FR-23).
 * Validates the transition and the reason server-side, then writes
 * the new verification status, the decision record and the audit
 * entry in one transaction. The NGO's role is untouched — only the
 * verification status changes.
 */
export const reviewNGOVerification = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in to review NGOs.");
    }
    await requireAdmin(request.auth.uid);
    const data = (request.data ?? {}) as Record<string, unknown>;
    const ngoUid = requiredString(data.ngoUid, "An NGO is required.");
    const decision = requiredString(
      data.decision,
      "A decision is required.",
    ) as VerificationDecision;
    if (
      decision !== "verified" &&
      decision !== "rejected" &&
      decision !== "suspended"
    ) {
      throw new ValidationError(
        "invalid-argument",
        "The decision must be verified, rejected or suspended.",
      );
    }
    const reason = typeof data.reason === "string" ? data.reason : "";
    const profileRef = db.collection("ngoProfiles").doc(ngoUid);
    const now = FieldValue.serverTimestamp();

    await db.runTransaction(async (tx) => {
      const snap = await tx.get(profileRef);
      if (!snap.exists) {
        throw new HttpsError("not-found", "NGO profile not found.");
      }
      const from = snap.data()?.verificationStatus as
        | VerificationState
        | undefined;
      validateVerificationDecision(
        from ?? "notSubmitted",
        decision,
        reason,
      );
      tx.update(profileRef, {
        verificationStatus: decision,
        updatedAt: now,
      });
      tx.set(db.collection("ngoVerifications").doc(), {
        ngoUid,
        status: decision,
        reviewerUid: request.auth?.uid ?? "",
        reviewedAt: now,
        decisionReason: reason.trim(),
      });
      tx.set(db.collection("auditLogs").doc(), {
        actorUid: request.auth?.uid ?? "",
        actorRole: "Admin",
        action: "verificationReviewed",
        entityType: "verification",
        entityId: ngoUid,
        timestamp: now,
        reason: reason.trim(),
        metadata: { decision },
      });
    });
    return { ngoUid, verificationStatus: decision };
  });
});

/**
 * Administrator suspension / reactivation (SRS FR-66). The same
 * guards as the app's `suspendUser`/`activateUser` run here: a
 * reason is required, an admin cannot suspend their own account,
 * and the only active administrator cannot be suspended. Suspension
 * also disables the Auth user and revokes refresh tokens, so the
 * account cannot keep using an existing session.
 */
export const setAccountStatus = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in to manage accounts.");
    }
    const callerUid = request.auth.uid;
    await requireAdmin(callerUid);
    const data = (request.data ?? {}) as Record<string, unknown>;
    const targetUid = requiredString(data.uid, "An account is required.");
    const newStatus = requiredString(
      data.status,
      "An account status is required.",
    );
    const reason = typeof data.reason === "string" ? data.reason : "";

    const targetDoc = await db.collection("users").doc(targetUid).get();
    if (!targetDoc.exists) {
      throw new HttpsError("not-found", "Account not found.");
    }
    const targetRole = (targetDoc.data()?.role as string | undefined) ?? "";
    const targetStatus = (targetDoc.data()?.accountStatus as string | undefined) ?? "";
    const admins = await db
      .collection("users")
      .where("role", "==", "Admin")
      .where("accountStatus", "==", "active")
      .get();
    const activeAdminCount = admins.docs.filter(
      (doc) => doc.id !== targetUid,
    ).length;

    validateAccountStatusChange({
      targetUid,
      callerUid,
      targetRole,
      targetStatus:
        targetStatus === "suspended" ? "suspended" : "active",
      newStatus: newStatus === "suspended" ? "suspended" : "active",
      activeAdminCount,
      reason,
    });
    // validateAccountStatusChange rejects any other status value
    // above; the cast below is safe after it.
    const status = newStatus as "active" | "suspended";
    const now = FieldValue.serverTimestamp();
    const userRef = db.collection("users").doc(targetUid);

    await db.runTransaction(async (tx) => {
      tx.update(userRef, { accountStatus: status, updatedAt: now });
      tx.set(db.collection("auditLogs").doc(), {
        actorUid: callerUid,
        actorRole: "Admin",
        action:
          status === "suspended"
            ? "accountSuspended"
            : "accountReactivated",
        entityType: "user",
        entityId: targetUid,
        timestamp: now,
        reason: reason.trim(),
        metadata: {},
      });
    });

    if (status === "suspended") {
      await auth.updateUser(targetUid, { disabled: true });
      await auth.revokeRefreshTokens(targetUid);
    } else {
      await auth.updateUser(targetUid, { disabled: false });
    }
    return { uid: targetUid, accountStatus: status };
  });
});

/**
 * Owner-only administrator provisioning (DEC-06 Option B).
 *
 * Only the project owner may call this: the caller's UID must equal
 * the `OWNER_UID` secret (set with
 * `firebase functions:secrets:set OWNER_UID=<uid>` — never commit
 * it). An existing account with the email is promoted to Admin; a
 * new one is created with the supplied password (at least 8
 * characters) and then given the Admin role and claim. Either way
 * the provisioning is audited.
 */
export const provisionAdmin = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in to provision admins.");
    }
    const ownerUid = process.env.OWNER_UID;
    if (!ownerUid) {
      throw new HttpsError(
        "failed-precondition",
        "OWNER_UID is not configured for this project. Ask the " +
          "project owner to set it before provisioning administrators.",
      );
    }
    if (!isOwnerUid(request.auth.uid, ownerUid)) {
      throw new HttpsError(
        "permission-denied",
        "Only the project owner can provision administrators.",
      );
    }
    const data = (request.data ?? {}) as Record<string, unknown>;
    const email = requiredString(
      data.email,
      "An email address is required.",
    ).toLowerCase();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new ValidationError(
        "invalid-argument",
        "Please enter a valid email address.",
      );
    }
    const displayName =
      typeof data.displayName === "string" ? data.displayName.trim() : "";
    const phone = typeof data.phone === "string" ? data.phone.trim() : "";

    let userRecord: UserRecord;
    let created = false;
    try {
      userRecord = await auth.getUserByEmail(email);
    } catch (error) {
      const code = (error as { code?: string }).code;
      if (code !== "auth/user-not-found") throw error;
      const password = data.password;
      if (typeof password !== "string" || password.length < 8) {
        throw new ValidationError(
          "invalid-argument",
          "A password of at least 8 characters is required to create " +
            "the administrator account.",
        );
      }
      userRecord = await auth.createUser({
        email,
        password,
        displayName: displayName === "" ? undefined : displayName,
      });
      created = true;
    }

    const now = FieldValue.serverTimestamp();
    await db
      .collection("users")
      .doc(userRecord.uid)
      .set(
        {
          displayName:
            displayName !== "" ? displayName : (userRecord.displayName ?? ""),
          phone,
          email,
          role: "Admin",
          accountStatus: "active",
          emailVerified: userRecord.emailVerified,
          createdAt: now,
          updatedAt: now,
        },
        { merge: true },
      );
    await auth.setCustomUserClaims(userRecord.uid, { role: "Admin" });
    await db.collection("auditLogs").doc().set({
      actorUid: request.auth.uid,
      actorRole: "Admin",
      action: created ? "adminAccountCreated" : "adminAccountPromoted",
      entityType: "user",
      entityId: userRecord.uid,
      timestamp: now,
      reason: "",
      metadata: {},
    });
    return { uid: userRecord.uid, role: "Admin", created };
  });
});

/* ------------------------------------------------------------------ */
/* Phase 6 — pickup workflow. Source only, NOT deployed (Blaze +     */
/* DEC-09 pending). Every handler: auth required; authority from     */
/* trusted users/ngoProfiles docs + Auth emailVerified, never a      */
/* client-supplied role; one Firestore transaction updates request,  */
/* donation counters/status, active lock, allocation, private        */
/* markers, pickupEvents, auditLogs and notifications atomically.    */
/* Private address/instructions/code never enter events,             */
/* notifications or audit metadata. `pickupRequestPrivate` is        */
/* donor/admin-readable only in rules — never the NGO, who writes    */
/* guesses to `pickupCodeAttempts` (NGO-writable, participant/admin  */
/* readable). Admins are monitoring-only for                         */
/* this workflow: no handler lets an admin approve/reject/collect/   */
/* deliver or change ownership.                                      */
/* ------------------------------------------------------------------ */

type Doc = Record<string, unknown>;
const str = (v: unknown): string => (typeof v === "string" ? v : "");
const num = (v: unknown): number =>
  typeof v === "number" && Number.isFinite(v) ? v : 0;
function toMs(v: unknown): number | null {
  if (v instanceof Timestamp) return v.toMillis();
  if (typeof v === "number" && Number.isFinite(v)) return v;
  if (typeof v === "string") {
    const parsed = Date.parse(v);
    return Number.isNaN(parsed) ? null : parsed;
  }
  if (v && typeof v === "object" &&
      typeof (v as Doc).toMillis === "function") {
    return ((v as Doc).toMillis as () => number)();
  }
  return null;
}
function storedCounters(d: Doc): {
  allocated: number; reserved: number; collected: number;
} {
  return { allocated: num(d.allocatedQuantity),
    reserved: num(d.reservedQuantity),
    collected: num(d.collectedQuantity) };
}
function donationWindow(d: Doc): DonationWindow {
  const total = num(d.totalQuantity);
  // Phase 6 donations must carry counters; there is no
  // totalQuantity fallback for legacy Phase 5 documents (they
  // need counters initialised before taking requests).
  if (typeof d.allocatedQuantity !== "number" ||
      typeof d.reservedQuantity !== "number" ||
      typeof d.collectedQuantity !== "number" ||
      typeof d.remainingQuantity !== "number") {
    throw new HttpsError("failed-precondition",
      "This donation's pickup counters have not been initialised.");
  }
  const c = storedCounters(d);
  const counters = deriveDonationCounters(
    total, c.allocated, c.reserved, c.collected);
  return {
    status: str(d.status) as DonationStatus,
    totalQuantity: total,
    divisible: d.divisible === true,
    remainingQuantity: counters.remainingQuantity,
    pickupStartMs: toMs(d.pickupStart) ?? 0,
    pickupEndMs: toMs(d.pickupEnd) ?? 0,
    safeUseDeadlineMs: toMs(d.safeUseDeadline) ?? 0,
    expiredAtMs: toMs(d.expiredAt),
  };
}
/**
 * Event/audit/notification actor. Client-path events carry the
 * triggering user's uid (rules require actorUid == auth.uid),
 * including client-triggered expiry whose actorRole is "System"
 * and actorName "FoodLink". The scheduled expiry has no user, so
 * Functions write actorUid: null with actorRole "System" /
 * actorName "FoodLink" (the Dart decoder maps null to "").
 */
interface Actor { uid: string | null; role: string; name: string }
function actorFrom(uid: string, userDoc: Doc | undefined): Actor {
  return { uid, role: str(userDoc?.role),
    name: str(userDoc?.displayName) };
}
function writeEvent(tx: Transaction, e: {
  donationId: string; requestId: string; donorUid: string;
  ngoUid: string; actor: Actor; eventType: string; description: string;
  fromStatus?: DonationStatus; toStatus?: DonationStatus;
  requestFromStatus?: RequestStatus;
  requestToStatus?: RequestStatus; reason?: string; quantity?: number;
}): void {
  // Status fields store Dart labels ("" when absent), matching
  // the client encoder; no private keys ever enter an event.
  tx.set(db.collection("pickupEvents").doc(), {
    donationId: e.donationId, requestId: e.requestId,
    donorUid: e.donorUid, ngoUid: e.ngoUid, actorUid: e.actor.uid,
    actorRole: e.actor.role, actorName: e.actor.name,
    eventType: e.eventType, description: e.description,
    fromStatus: e.fromStatus ? donationStatusLabel[e.fromStatus] : "",
    toStatus: e.toStatus ? donationStatusLabel[e.toStatus] : "",
    requestFromStatus: e.requestFromStatus
      ? requestStatusLabel[e.requestFromStatus] : "",
    requestToStatus: e.requestToStatus
      ? requestStatusLabel[e.requestToStatus] : "",
    reason: e.reason ?? "", quantity: e.quantity ?? null,
    eventAt: FieldValue.serverTimestamp(),
  });
}
function writeAudit(tx: Transaction, actor: Actor, action: string,
  entityId: string, reason = "", metadata: Doc = {},
  entityType = "pickupRequest"): void {
  tx.set(db.collection("auditLogs").doc(), {
    actorUid: actor.uid, actorRole: actor.role, action,
    entityType, entityId,
    timestamp: FieldValue.serverTimestamp(), reason, metadata,
  });
}
/**
 * Direct notification: recipientUid set, recipientRole null.
 * Admin-role notification: recipientUid null, recipientRole
 * "Admin" (one document for all admins, as the Dart encoder
 * writes it). Never carries private text.
 */
function notify(tx: Transaction, recipientUid: string,
  actor: Actor, type: string, title: string,
  body: string, donationId: string, requestId: string): void {
  if (!recipientUid || recipientUid === actor.uid) return;
  tx.set(db.collection("notifications").doc(), {
    recipientUid, recipientRole: null, actorUid: actor.uid, type,
    title, body, relatedDonationId: donationId,
    relatedRequestId: requestId,
    createdAt: FieldValue.serverTimestamp(), readAt: null,
  });
}
function notifyAdmins(tx: Transaction, actor: Actor, type: string,
  title: string, body: string, donationId: string,
  requestId: string): void {
  tx.set(db.collection("notifications").doc(), {
    recipientUid: null, recipientRole: "Admin", actorUid: actor.uid,
    type, title, body, relatedDonationId: donationId,
    relatedRequestId: requestId,
    createdAt: FieldValue.serverTimestamp(), readAt: null,
  });
}
const lockRef = (donationId: string, ngoUid: string) =>
  db.collection("activePickupRequests").doc(`${donationId}_${ngoUid}`);
const approvedNgoRef = (donationId: string, ngoUid: string) =>
  db.collection("donationPrivate").doc(donationId)
    .collection("approvedNgos").doc(ngoUid);

/** Lock document in the Dart shape; preserves createdAt. */
function writeLock(tx: Transaction, donationId: string,
  donorUid: string, ngoUid: string, requestId: string,
  status: "active" | "released", existing: Doc | null): void {
  const now = FieldValue.serverTimestamp();
  tx.set(lockRef(donationId, ngoUid), {
    donationId, donorUid, ngoUid, requestId, status,
    createdAt: existing?.createdAt ?? now, updatedAt: now,
  });
}
/** approvedNgos marker in the Dart shape; preserves approvedAt. */
function writeMarker(tx: Transaction, donationId: string,
  ngoUid: string, requestId: string, active: boolean,
  existing: Doc | null): void {
  const now = FieldValue.serverTimestamp();
  tx.set(approvedNgoRef(donationId, ngoUid), {
    requestId, active,
    approvedAt: active && existing?.active !== true
      ? now : (existing?.approvedAt ?? now),
    updatedAt: now,
  });
}

async function loadRequestDonation(tx: Transaction, requestId: string) {
  const requestRef = db.collection("pickupRequests").doc(requestId);
  const requestSnap = await tx.get(requestRef);
  if (!requestSnap.exists) {
    throw new HttpsError("not-found", "Pickup request not found.");
  }
  const request = requestSnap.data() as Doc;
  const donationId = str(request.donationId);
  const donationRef = db.collection("donations").doc(donationId);
  const donationSnap = await tx.get(donationRef);
  if (!donationSnap.exists) {
    throw new HttpsError("not-found", "Donation not found.");
  }
  return { requestRef, request, donationRef, donationId,
    donation: donationSnap.data() as Doc };
}
/**
 * Counter/status write shared by allocation-changing handlers.
 * Callers pass the post-transition allocated/reserved/collected
 * (see deriveDonationCounters for the definitions); only the
 * workflow counter/status fields move, so expiredAt,
 * moderationReason, statusBeforeReview, cancelledByAdmin and
 * cancellationReason are preserved unless the caller sets them.
 */
function writeDonationCounters(tx: Transaction,
  donationRef: DocumentReference, donation: Doc,
  counters: { allocated: number; reserved: number; collected: number },
  flags: { allDelivered?: boolean; closedByExpiry?: boolean;
    justRefused?: boolean;
    justCollected?: boolean; expiring?: boolean } = {},
  extra: Doc = {}): DonationStatus {
  const total = num(donation.totalQuantity);
  const derived = deriveDonationCounters(total, counters.allocated,
    counters.reserved, counters.collected);
  const status = deriveDonationStatus({
    currentStatus: str(donation.status) as DonationStatus,
    totalQuantity: total, allocatedQuantity: counters.allocated,
    reservedQuantity: counters.reserved,
    collectedQuantity: counters.collected, ...flags });
  tx.update(donationRef, { ...derived, status, ...extra,
    updatedAt: FieldValue.serverTimestamp() });
  return status;
}

/**
 * NGO submits a pickup request. Pending holds no quantity.
 * Idempotency: pass `requestId` or `idempotencyKey`; a retry with
 * the same identity returns the existing request instead of
 * creating a duplicate, and the active lock refuses a second
 * active request by the same NGO for the same donation.
 */
export const submitPickupRequest = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const ngoUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const donationId = requiredString(data.donationId, "A donation is required.");
    let requestId = str(data.requestId).trim();
    if (requestId === "" && str(data.idempotencyKey).trim() !== "") {
      requestId = "req_" + createHash("sha256")
        .update(`${ngoUid}:${str(data.idempotencyKey).trim()}`)
        .digest("hex").slice(0, 40);
    }
    if (requestId !== "" && !/^[A-Za-z0-9_-]{1,128}$/.test(requestId)) {
      throw new ValidationError("invalid-argument", "Invalid request id.");
    }
    if (requestId === "") {
      requestId = db.collection("pickupRequests").doc().id;
    }
    const message = validateReason(data.message ?? "", false);
    const fbUser = await auth.getUser(ngoUid);
    const nowMs = Date.now();
    const requestRef = db.collection("pickupRequests").doc(requestId);

    return db.runTransaction(async (tx) => {
      const [userSnap, ngoSnap, donationSnap, lockSnap, existingSnap] =
        await Promise.all([
          tx.get(db.collection("users").doc(ngoUid)),
          tx.get(db.collection("ngoProfiles").doc(ngoUid)),
          tx.get(db.collection("donations").doc(donationId)),
          tx.get(lockRef(donationId, ngoUid)),
          tx.get(requestRef),
        ]);
      if (!donationSnap.exists) {
        throw new HttpsError("not-found", "Donation not found.");
      }
      const donation = donationSnap.data() as Doc;
      const donorUid = str(donation.donorUid);
      const lock = lockSnap.exists ? lockSnap.data() as Doc : null;
      const replay = checkActiveLock(
        lock ? { status: str(lock.status), requestId: str(lock.requestId) }
          : null, requestId);
      if (existingSnap.exists) {
        const existing = existingSnap.data() as Doc;
        if (str(existing.ngoUid) === ngoUid &&
            str(existing.donationId) === donationId) {
          return { requestId, status: str(existing.status),
            idempotent: true };
        }
        throw new HttpsError("already-exists",
          "A pickup request with this id already exists.");
      }
      if (replay) { // lock points at this id but doc missing: inconsistent
        throw new HttpsError("already-exists",
          "You already have an active pickup request for this donation.");
      }
      const actor = actorFrom(ngoUid, userSnap.data() as Doc | undefined);
      validatePickupEligibility({
        role: actor.role,
        accountStatus: str((userSnap.data() as Doc | undefined)?.accountStatus),
        emailVerified: fbUser.emailVerified,
        ngoVerificationStatus:
          str((ngoSnap.data() as Doc | undefined)?.verificationStatus),
        ngoUid, donorUid });
      const { quantity, proposedPickupTimeMs } =
        validateRequestQuantityTime({
          requestedQuantity: data.requestedQuantity,
          proposedPickupTimeMs: toMs(data.proposedPickupTime),
          donation: donationWindow(donation), nowMs });
      // Unit must match the donation (Dart create validation).
      const unit = str(donation.unit).trim() || "portions";
      if (str(data.unit).trim() !== "" &&
          str(data.unit).trim() !== unit) {
        throw new ValidationError("invalid-argument",
          "The request unit does not match the donation.");
      }
      const userDoc = userSnap.data() as Doc | undefined;
      const ngoName = str((ngoSnap.data() as Doc | undefined)
        ?.organizationName) || actor.name;
      const phone = str(userDoc?.phone).trim();
      const email = str(userDoc?.email).trim() || (fbUser.email ?? "");
      const ngoContact = phone === "" ? email : `${email} • ${phone}`;
      const now = FieldValue.serverTimestamp();
      // Exact Dart request encoder shape; never pickupInstructions
      // or pickupCode here.
      tx.set(requestRef, {
        donationId, donorUid, ngoUid,
        donationName: str(donation.foodName), ngoName, ngoContact,
        requestedQuantity: quantity, unit,
        proposedPickupTime: Timestamp.fromMillis(proposedPickupTimeMs),
        confirmedPickupTime: null, status: "pending", message, reason: "",
        collectedQuantity: null, collectedAt: null, deliveredAt: null,
        distributedQuantity: null, beneficiaryCount: null,
        distributionNote: "",
        rescheduleProposal: null, noShowReport: null, expiredAt: null,
        collectionRejection: null, remainingAfterDistribution: null,
        distributionException: null, statusBeforeDispute: null,
        handover: null, createdAt: now, updatedAt: now,
      });
      writeLock(tx, donationId, donorUid, ngoUid, requestId,
        "active", lock);
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType: "requestReceived",
        description: "Pickup request submitted.",
        requestToStatus: "pending", quantity });
      writeAudit(tx, actor, "pickupRequestSubmitted", requestId);
      notify(tx, donorUid, actor, "requestReceived",
        "New pickup request",
        "An NGO requested a pickup for your donation.",
        donationId, requestId);
      return { requestId, status: "pending", idempotent: false };
    });
  });
});

/**
 * Donor approves or rejects a pending request. Approval re-checks
 * NGO eligibility (email + verification + active account) and the
 * allocation rules against current counters inside the
 * transaction, so concurrent approvals cannot over-allocate.
 */
export const decidePickupRequest = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const callerUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const requestId = requiredString(data.requestId, "A request is required.");
    const decision = str(data.decision).trim();
    if (decision !== "approve" && decision !== "reject") {
      throw new ValidationError("invalid-argument",
        "Decision must be approve or reject.");
    }
    const reason = validateReason(data.reason ?? "", decision === "reject");
    // NGO identity for the Auth email check comes from the stored
    // request (re-read and re-verified inside the transaction).
    const preSnap = await db.collection("pickupRequests").doc(requestId).get();
    if (!preSnap.exists) {
      throw new HttpsError("not-found", "Pickup request not found.");
    }
    const ngoUid = str((preSnap.data() as Doc).ngoUid);
    const ngoAuth = await auth.getUser(ngoUid);
    const nowMs = Date.now();

    return db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationRef, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const [callerSnap, ngoUserSnap, ngoProfileSnap, allocationsSnap,
        markerSnap, lockSnap] = await Promise.all([
        tx.get(db.collection("users").doc(callerUid)),
        tx.get(db.collection("users").doc(ngoUid)),
        tx.get(db.collection("ngoProfiles").doc(ngoUid)),
        tx.get(db.collection("allocations")
          .where("donationId", "==", donationId)),
        tx.get(approvedNgoRef(donationId, ngoUid)),
        tx.get(lockRef(donationId, ngoUid)),
      ]);
      const lockDoc = lockSnap.exists ? lockSnap.data() as Doc : null;
      const markerDoc = markerSnap.exists
        ? markerSnap.data() as Doc : null;
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      if (actor.role !== "Donor" || callerUid !== str(req.donorUid)) {
        throw new HttpsError("permission-denied",
          "Only the donor on this pickup can decide the request.");
      }
      const donorUid = str(req.donorUid);
      const from = str(req.status) as RequestStatus;
      const to: RequestStatus = decision === "approve" ? "approved" : "rejected";
      validateRequestTransition(from, to);
      const now = FieldValue.serverTimestamp();

      if (decision === "reject") {
        tx.update(requestRef, { status: to, reason, updatedAt: now });
        writeLock(tx, donationId, donorUid, ngoUid, requestId,
          "released", lockDoc);
        if (markerSnap.exists) {
          writeMarker(tx, donationId, ngoUid, requestId, false,
            markerDoc);
        }
        writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
          eventType: "requestRejected", description: "Pickup request rejected.",
          requestFromStatus: from, requestToStatus: to, reason,
          quantity: num(req.requestedQuantity) });
        writeAudit(tx, actor, "pickupRequestRejected", requestId, reason);
        notify(tx, ngoUid, actor, "requestRejected",
          "Pickup request rejected",
          "The donor could not accept your pickup request.",
          donationId, requestId);
        return { requestId, status: to };
      }

      validatePickupEligibility({
        role: str((ngoUserSnap.data() as Doc | undefined)?.role),
        accountStatus:
          str((ngoUserSnap.data() as Doc | undefined)?.accountStatus),
        emailVerified: ngoAuth.emailVerified,
        ngoVerificationStatus:
          str((ngoProfileSnap.data() as Doc | undefined)?.verificationStatus),
        ngoUid, donorUid });
      const window = donationWindow(donation);
      const counters = storedCounters(donation);
      const activeAllocations = allocationsSnap.docs
        .map((d) => ({ id: d.id, data: d.data() as Doc }))
        .filter((a) => str(a.data.status) === "active");
      const { reservedQuantity, allocatedDelta } =
        validateApprovalAllocation({
        donation: window,
        allocatedQuantity: counters.allocated,
        requestedQuantity: num(req.requestedQuantity),
        hasActiveAllocation: activeAllocations.length > 0,
        sameNgoHasActiveAllocation: activeAllocations.some(
          (a) => str(a.data.ngoUid) === ngoUid && a.id !== requestId),
        nowMs });
      tx.update(requestRef, { status: to, reason: "", updatedAt: now });
      tx.set(db.collection("allocations").doc(requestId), {
        donationId, donorUid, ngoUid, reservedQuantity,
        collectedQuantity: 0, status: "active",
        createdAt: now, updatedAt: now });
      writeLock(tx, donationId, donorUid, ngoUid, requestId,
        "active", lockDoc);
      // Marker only: the private document itself is created when
      // the donor confirms pickup details, so no exact address
      // exists before then.
      writeMarker(tx, donationId, ngoUid, requestId, true, markerDoc);
      const donationStatus = writeDonationCounters(
        tx, donationRef, donation, {
          allocated: counters.allocated + allocatedDelta,
          reserved: counters.reserved + reservedQuantity,
          collected: counters.collected });
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType: "requestApproved", description: "Pickup request approved.",
        fromStatus: str(donation.status) as DonationStatus,
        toStatus: donationStatus,
        requestFromStatus: from, requestToStatus: to,
        quantity: reservedQuantity });
      writeAudit(tx, actor, "pickupRequestApproved", requestId, "",
        { reservedQuantity });
      notify(tx, ngoUid, actor, "requestApproved",
        "Pickup request approved",
        "The donor approved your pickup request.",
        donationId, requestId);
      return { requestId, status: to, reservedQuantity };
    });
  });
});

/**
 * Donor schedules an approved (or no-show, rescheduling) pickup,
 * or updates a scheduled one's time/instructions: sets the
 * confirmed time, stores the private address/instructions in
 * `donationPrivate/{donationId}` (readable by the approved NGO
 * only while its marker is active) and issues the one-time
 * 6-digit code in `pickupRequestPrivate/{requestId}` only —
 * donor/admin-readable in rules, never the NGO. The code cannot
 * change once created and failed attempts are not reset by a
 * reschedule (Dart planner). Code/instructions are never returned
 * to the NGO, nor written to events/notifications/audit.
 */
export const confirmPickup = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const callerUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const requestId = requiredString(data.requestId, "A request is required.");
    const instructions = str(data.pickupInstructions).trim();
    if (instructions === "") {
      throw new ValidationError("invalid-argument",
        "Please add the pickup address and instructions for the NGO.");
    }
    if (instructions.length > 500) {
      throw new ValidationError("invalid-argument",
        "Pickup instructions must be 500 characters or fewer.");
    }
    const exactAddress = str(data.exactAddress).trim() || instructions;
    const nowMs = Date.now();
    return db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      const [callerSnap, allocationSnap, privateSnap,
        donationPrivateSnap, markerSnap] = await Promise.all([
        tx.get(db.collection("users").doc(callerUid)),
        tx.get(db.collection("allocations").doc(requestId)),
        tx.get(db.collection("pickupRequestPrivate").doc(requestId)),
        tx.get(db.collection("donationPrivate").doc(donationId)),
        tx.get(approvedNgoRef(donationId, ngoUid)),
      ]);
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      if (actor.role !== "Donor" || callerUid !== donorUid) {
        throw new HttpsError("permission-denied",
          "Only the donor on this pickup can confirm it.");
      }
      if (str(donation.status) === "cancelled" ||
          str(donation.status) === "expired") {
        throw new HttpsError("failed-precondition",
          "This pickup can no longer be changed.");
      }
      const from = str(req.status) as RequestStatus;
      if (from !== "scheduled") {
        validateRequestTransition(from, "scheduled");
      }
      if (!allocationSnap.exists ||
          str((allocationSnap.data() as Doc).status) !== "active") {
        throw new HttpsError("failed-precondition",
          "This request has no active allocation.");
      }
      const confirmedMs = validateConfirmedPickupTime(
        toMs(data.confirmedPickupTime), donationWindow(donation), nowMs);
      const priv = privateSnap.exists ? privateSnap.data() as Doc : null;
      const existingCode = str(priv?.pickupCode);
      const pickupCode = existingCode !== "" ? existingCode
        : String(randomInt(0, 1000000)).padStart(6, "0");
      const callerDoc = callerSnap.data() as Doc | undefined;
      const donorContact = str(data.donorContact).trim() ||
        str(callerDoc?.phone).trim() || str(callerDoc?.email).trim();
      const now = FieldValue.serverTimestamp();
      tx.update(requestRef, { status: "scheduled",
        confirmedPickupTime: Timestamp.fromMillis(confirmedMs),
        updatedAt: now });
      tx.set(db.collection("donationPrivate").doc(donationId), {
        donorUid, exactAddress, pickupInstructions: instructions,
        donorContact,
        createdAt: (donationPrivateSnap.exists
          ? (donationPrivateSnap.data() as Doc).createdAt : undefined)
          ?? now,
        updatedAt: now });
      tx.set(db.collection("pickupRequestPrivate").doc(requestId), {
        donationId, donorUid, ngoUid, pickupCode,
        failedCodeAttempts: num(priv?.failedCodeAttempts),
        pickupInstructions: instructions,
        createdAt: priv?.createdAt ?? now, updatedAt: now });
      writeMarker(tx, donationId, ngoUid, requestId, true,
        markerSnap.exists ? markerSnap.data() as Doc : null);
      const eventType = from === "scheduled"
        ? "pickupUpdated" : "pickupConfirmed";
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType, description: "Pickup scheduled.",
        fromStatus: str(donation.status) as DonationStatus,
        toStatus: str(donation.status) as DonationStatus,
        requestFromStatus: from, requestToStatus: "scheduled" });
      writeAudit(tx, actor, eventType, requestId);
      notify(tx, ngoUid, actor, eventType,
        "Pickup scheduled",
        "The donor confirmed your pickup time. " +
        "Private pickup details are in the app.",
        donationId, requestId);
      // Donor may read the code from pickupRequestPrivate via rules;
      // it is not echoed in notifications/events.
      return { requestId, status: "scheduled" };
    });
  });
});

/**
 * Pending NGO withdraw, or approved/scheduled participant cancel
 * (DEC-04: mandatory reason, strictly before the scheduled time).
 * Releases any allocation and the active lock. Admins cannot use
 * this path.
 */
export const cancelPickupRequest = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const callerUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const requestId = requiredString(data.requestId, "A request is required.");
    const nowMs = Date.now();
    return db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationRef, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      const [callerSnap, allocationSnap, markerSnap, lockSnap] =
        await Promise.all([
        tx.get(db.collection("users").doc(callerUid)),
        tx.get(db.collection("allocations").doc(requestId)),
        tx.get(approvedNgoRef(donationId, ngoUid)),
        tx.get(lockRef(donationId, ngoUid)),
      ]);
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      const from = str(req.status) as RequestStatus;
      const { reason } = validateCancelPickup({
        status: from, actorRole: actor.role,
        isParticipant: callerUid === donorUid || callerUid === ngoUid,
        isRequestingNgo: callerUid === ngoUid && actor.role === "NGO",
        reason: data.reason, nowMs,
        scheduledPickupTimeMs:
          toMs(req.confirmedPickupTime) ?? toMs(req.proposedPickupTime) });
      const allocation = allocationSnap.exists
        ? allocationSnap.data() as Doc : null;
      const now = FieldValue.serverTimestamp();
      let donationStatus = str(donation.status) as DonationStatus;
      if (allocation && str(allocation.status) === "active") {
        tx.update(db.collection("allocations").doc(requestId),
          { status: "released", updatedAt: now });
        // Cancelling an approved pickup releases its committed
        // quantity: allocated and reserved both drop (non-divisible
        // allocated held the full lot).
        const c = storedCounters(donation);
        const delta = donation.divisible === true
          ? num(req.requestedQuantity) : num(donation.totalQuantity);
        donationStatus = writeDonationCounters(
          tx, donationRef, donation, {
            allocated: c.allocated - delta,
            reserved: c.reserved - num(allocation.reservedQuantity),
            collected: c.collected });
      }
      tx.update(requestRef, { status: "cancelled", reason,
        rescheduleProposal: null, updatedAt: now });
      writeLock(tx, donationId, donorUid, ngoUid, requestId,
        "released", lockSnap.exists ? lockSnap.data() as Doc : null);
      if (markerSnap.exists) {
        writeMarker(tx, donationId, ngoUid, requestId, false,
          markerSnap.data() as Doc);
      }
      const eventType = from === "pending"
        ? "requestCancelled" : "pickupCancelled";
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType, description: "Pickup cancelled.",
        fromStatus: str(donation.status) as DonationStatus,
        toStatus: donationStatus,
        requestFromStatus: from, requestToStatus: "cancelled", reason,
        quantity: num(req.requestedQuantity) });
      writeAudit(tx, actor, eventType, requestId, reason);
      const otherUid = callerUid === donorUid ? ngoUid : donorUid;
      notify(tx, otherUid, actor, eventType, "Pickup cancelled",
        "A pickup for this donation was cancelled.",
        donationId, requestId);
      return { requestId, status: "cancelled" };
    });
  });
});

/**
 * Donor confirms the handover in the app when the pickup code
 * cannot be used (DEC-03 fallback). Scheduled pickups only, once,
 * with a reason; writes the Dart handover map
 * `{method: "donorConfirmed", confirmedAt, confirmedById, reason}`.
 * The NGO then records collection via `confirmCollection`
 * without a code. Only the donor can write this — the NGO cannot
 * confirm its own handover.
 */
export const confirmHandover = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const callerUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const requestId = requiredString(data.requestId, "A request is required.");
    const reason = validateReason(data.reason, true);
    return db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const callerSnap = await tx.get(db.collection("users").doc(callerUid));
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      if (actor.role !== "Donor" || callerUid !== donorUid) {
        throw new HttpsError("permission-denied",
          "Only the donor on this pickup can confirm the handover.");
      }
      if (str(req.status) !== "scheduled") {
        throw new HttpsError("failed-precondition",
          "Confirm the pickup time before the handover.");
      }
      if (req.handover != null) {
        throw new HttpsError("failed-precondition",
          "The handover has already been confirmed.");
      }
      const now = FieldValue.serverTimestamp();
      tx.update(requestRef, {
        handover: { method: "donorConfirmed",
          confirmedAt: Timestamp.now(), confirmedById: callerUid,
          reason },
        updatedAt: now });
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType: "handoverConfirmed",
        description: "Donor confirmed the handover without the " +
          "pickup code.",
        fromStatus: str(donation.status) as DonationStatus,
        toStatus: str(donation.status) as DonationStatus,
        requestFromStatus: "scheduled",
        requestToStatus: "scheduled", reason });
      writeAudit(tx, actor, "handoverConfirmed", requestId, reason);
      notify(tx, ngoUid, actor, "handoverConfirmed",
        "Handover confirmed",
        "The donor confirmed the handover. Record the collected " +
        "quantity to finish the collection.",
        donationId, requestId);
      return { requestId, status: "scheduled" };
    });
  });
});

/**
 * NGO refuses unsafe food at a scheduled pickup (FR-49): request
 * scheduled -> cancelled with a `collectionRejection` map and
 * collected quantity 0, allocation -> `refused`. The refused
 * quantity stays in `allocatedQuantity` (not re-offered);
 * reserved drops. A fully refused listing closes as cancelled.
 * Donor and admins (role-addressed) are notified.
 */
export const refuseCollection = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const callerUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const requestId = requiredString(data.requestId, "A request is required.");
    const refusal = validateCollectionRefusal(data.reason, data.note);
    return db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationRef, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      const [callerSnap, allocationSnap, markerSnap, lockSnap] =
        await Promise.all([
          tx.get(db.collection("users").doc(callerUid)),
          tx.get(db.collection("allocations").doc(requestId)),
          tx.get(approvedNgoRef(donationId, ngoUid)),
          tx.get(lockRef(donationId, ngoUid)),
        ]);
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      if (actor.role !== "NGO" || callerUid !== ngoUid) {
        throw new HttpsError("permission-denied",
          "Only the NGO on this pickup can refuse the collection.");
      }
      if (str(req.status) !== "scheduled") {
        throw new HttpsError("failed-precondition",
          "Food can be refused only at a scheduled pickup.");
      }
      if (!allocationSnap.exists ||
          str((allocationSnap.data() as Doc).status) !== "active") {
        throw new HttpsError("failed-precondition",
          "This request has no active allocation.");
      }
      const allocation = allocationSnap.data() as Doc;
      const now = FieldValue.serverTimestamp();
      tx.update(db.collection("allocations").doc(requestId),
        { status: "refused", collectedQuantity: 0, updatedAt: now });
      const c = storedCounters(donation);
      const after = { allocated: c.allocated,
        reserved: c.reserved - num(allocation.reservedQuantity),
        collected: c.collected };
      const predicted = deriveDonationStatus({
        currentStatus: str(donation.status) as DonationStatus,
        totalQuantity: num(donation.totalQuantity),
        allocatedQuantity: after.allocated,
        reservedQuantity: after.reserved,
        collectedQuantity: after.collected, justRefused: true });
      const donationStatus = writeDonationCounters(
        tx, donationRef, donation, after, { justRefused: true },
        predicted === "cancelled"
          ? { cancellationReason: "Not accepted at collection." }
          : {});
      tx.update(requestRef, { status: "cancelled",
        reason: refusal.decisionReason, collectedQuantity: 0,
        collectionRejection: { reason: refusal.reason,
          recordedAt: Timestamp.now(), note: refusal.note },
        rescheduleProposal: null, updatedAt: now });
      writeLock(tx, donationId, donorUid, ngoUid, requestId,
        "released", lockSnap.exists ? lockSnap.data() as Doc : null);
      if (markerSnap.exists) {
        writeMarker(tx, donationId, ngoUid, requestId, false,
          markerSnap.data() as Doc);
      }
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType: "collectionRefused",
        description: "Food was not accepted at collection. " +
          "Nothing was collected; the allocation is closed.",
        fromStatus: str(donation.status) as DonationStatus,
        toStatus: donationStatus,
        requestFromStatus: "scheduled",
        requestToStatus: "cancelled",
        reason: refusal.decisionReason, quantity: 0 });
      writeAudit(tx, actor, "collectionRefused", requestId,
        refusal.decisionReason);
      notify(tx, donorUid, actor, "collectionRefused",
        "Food not accepted at collection",
        "The NGO did not accept the food at collection.",
        donationId, requestId);
      notifyAdmins(tx, actor, "collectionRefused",
        "Food refused at collection",
        "An NGO did not accept food at collection.",
        donationId, requestId);
      return { requestId, status: "cancelled", donationStatus };
    });
  });
});

/**
 * Collection confirmation (DEC-03), by the pickup's NGO only.
 * Either a donor-confirmed handover is already recorded on the
 * request (`handover.method == "donorConfirmed"`,
 * `confirmedById` = donor, with a reason — written by
 * `confirmHandover`, never asserted by the collecting client),
 * or the NGO presents the one-time code, compared here against
 * `pickupRequestPrivate` (which the NGO can never read). Each
 * entered code is recorded in `pickupCodeAttempts` (attemptCount
 * 1-5); a wrong code commits the incremented count, then
 * refuses; the code locks after 5 failures. The code never
 * enters events/notifications/audit. Counters: allocated is
 * unchanged (collection shortfall stays committed), reserved
 * drops by the allocation quantity, collected rises by the
 * recorded quantity. Lock and approved-NGO marker stay active
 * while the request holds its allocation (collected/delivered).
 */
export const confirmCollection = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const callerUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const requestId = requiredString(data.requestId, "A request is required.");

    const outcome = await db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationRef, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      const [callerSnap, allocationSnap, privateSnap, attemptsSnap,
        markerSnap, lockSnap] = await Promise.all([
          tx.get(db.collection("users").doc(callerUid)),
          tx.get(db.collection("allocations").doc(requestId)),
          tx.get(db.collection("pickupRequestPrivate").doc(requestId)),
          tx.get(db.collection("pickupCodeAttempts").doc(requestId)),
          tx.get(approvedNgoRef(donationId, ngoUid)),
          tx.get(lockRef(donationId, ngoUid)),
        ]);
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      if (actor.role !== "NGO" || callerUid !== ngoUid) {
        throw new HttpsError("permission-denied",
          "Only the NGO on this pickup can confirm collection.");
      }
      const from = str(req.status) as RequestStatus;
      validateRequestTransition(from, "collected");
      if (str(donation.status) === "cancelled" ||
          str(donation.status) === "expired" ||
          str(donation.status) === "underReview") {
        throw new HttpsError("failed-precondition",
          "This donation cannot be collected.");
      }
      if (Date.now() > (toMs(donation.safeUseDeadline) ?? 0)) {
        throw new HttpsError("failed-precondition",
          "This food is past its safe-use deadline and must not " +
          "be collected.");
      }
      if (!allocationSnap.exists ||
          str((allocationSnap.data() as Doc).status) !== "active") {
        throw new HttpsError("failed-precondition",
          "No active allocation exists for this pickup.");
      }
      const allocation = allocationSnap.data() as Doc;
      const priv = privateSnap.exists ? privateSnap.data() as Doc : {};
      const donorConfirmed = isDonorConfirmedHandover(
        req.handover, donorUid);
      if (donorConfirmed && str(data.pickupCode).trim() !== "") {
        throw new ValidationError("invalid-argument",
          "A donor-confirmed handover does not use a pickup code.");
      }
      if (!donorConfirmed && req.handover != null) {
        throw new HttpsError("failed-precondition",
          "The handover has already been confirmed.");
      }
      const collectedQuantity = validateCollectionQuantity(
        data.collectedQuantity, num(allocation.reservedQuantity));
      const attempt = evaluateCollectionAttempt({
        pickupCode: data.pickupCode,
        expectedCode: str(priv.pickupCode),
        failedCodeAttempts: num(priv.failedCodeAttempts),
        donorConfirmedRecorded: donorConfirmed });
      const now = FieldValue.serverTimestamp();
      const enteredCode = str(data.pickupCode).trim().slice(0, 6);
      const priorAttempts = attemptsSnap.exists
        ? num((attemptsSnap.data() as Doc).attemptCount) : 0;
      if (!attempt.ok) {
        // Commit the attempt increment, then refuse below. The
        // guessed code lives only in pickupCodeAttempts (the
        // Dart schema); events/audit carry counts only.
        tx.set(db.collection("pickupRequestPrivate").doc(requestId),
          { failedCodeAttempts: attempt.failedCodeAttempts,
            updatedAt: now },
          { merge: true });
        tx.set(db.collection("pickupCodeAttempts").doc(requestId), {
          donationId, donorUid, ngoUid, attemptedCode: enteredCode,
          attemptCount: Math.min(5, Math.max(
            priorAttempts + 1, attempt.failedCodeAttempts)),
          updatedAt: now });
        writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
          eventType: "pickupCodeFailed",
          description: "Incorrect pickup code entered.",
          fromStatus: str(donation.status) as DonationStatus,
          toStatus: str(donation.status) as DonationStatus,
          requestFromStatus: from, requestToStatus: from });
        writeAudit(tx, actor, "pickupCodeFailed", requestId, "",
          { attemptCount: attempt.failedCodeAttempts,
            codeLocked: attempt.codeLocked });
        return { ok: false as const, message: attempt.message };
      }
      if (attempt.method === "pickupCode") {
        tx.set(db.collection("pickupCodeAttempts").doc(requestId), {
          donationId, donorUid, ngoUid, attemptedCode: enteredCode,
          attemptCount: Math.min(5, priorAttempts + 1),
          updatedAt: now });
      }
      tx.update(db.collection("allocations").doc(requestId),
        { status: "collected", collectedQuantity, updatedAt: now });
      const c = storedCounters(donation);
      const donationStatus = writeDonationCounters(
        tx, donationRef, donation, {
          allocated: c.allocated,
          reserved: c.reserved - num(allocation.reservedQuantity),
          collected: c.collected + collectedQuantity },
        { justCollected: true });
      tx.update(requestRef, { status: "collected", collectedQuantity,
        collectedAt: now, rescheduleProposal: null, updatedAt: now,
        handover: donorConfirmed ? req.handover : {
          method: "pickupCode", confirmedAt: Timestamp.now(),
          confirmedById: callerUid, reason: "" } });
      // One-time code: clear it so it can never be replayed.
      tx.set(db.collection("pickupRequestPrivate").doc(requestId),
        { pickupCode: "", updatedAt: now }, { merge: true });
      writeLock(tx, donationId, donorUid, ngoUid, requestId,
        "active", lockSnap.exists ? lockSnap.data() as Doc : null);
      if (markerSnap.exists) {
        writeMarker(tx, donationId, ngoUid, requestId, true,
          markerSnap.data() as Doc);
      }
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType: "donationCollected",
        description: "Collection confirmed.",
        fromStatus: str(donation.status) as DonationStatus,
        toStatus: donationStatus,
        requestFromStatus: from, requestToStatus: "collected",
        quantity: collectedQuantity });
      writeAudit(tx, actor, "donationCollected", requestId, "",
        { method: attempt.method, collectedQuantity });
      notify(tx, donorUid, actor, "donationCollected",
        "Pickup collected", "Your donation pickup was collected.",
        donationId, requestId);
      return { ok: true as const, collectedQuantity };
    });
    if (!outcome.ok) {
      throw new HttpsError("failed-precondition", outcome.message);
    }
    return { requestId, status: "collected",
      collectedQuantity: outcome.collectedQuantity };
  });
});

/**
 * NGO records distribution of a collected pickup
 * (collected -> delivered): allocation -> `delivered`,
 * `distributionRecords/{requestId}` in the Dart shape, counters
 * unchanged. Donation completes only when nothing remains
 * requestable/reserved and every non-released allocation is
 * delivered or refused (collected need not equal the total
 * after a shortfall).
 */
export const recordDistribution = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in.");
    const callerUid = request.auth.uid;
    const data = (request.data ?? {}) as Doc;
    const requestId = requiredString(data.requestId, "A request is required.");
    return db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationRef, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      const [callerSnap, siblingsSnap, allocationsSnap, allocationSnap,
        existingRecordSnap] = await Promise.all([
        tx.get(db.collection("users").doc(callerUid)),
        tx.get(db.collection("pickupRequests")
          .where("donationId", "==", donationId)),
        tx.get(db.collection("allocations")
          .where("donationId", "==", donationId)),
        tx.get(db.collection("allocations").doc(requestId)),
        tx.get(db.collection("distributionRecords").doc(requestId)),
      ]);
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      if (actor.role !== "NGO" || callerUid !== ngoUid) {
        throw new HttpsError("permission-denied",
          "Only the NGO on this pickup can record distribution.");
      }
      const from = str(req.status) as RequestStatus;
      const collected = typeof req.collectedQuantity === "number"
        ? req.collectedQuantity : num(req.requestedQuantity);
      const dist = validateDistribution({
        status: from, collectedQuantity: collected,
        distributedQuantity: data.distributedQuantity,
        beneficiaryCount: data.beneficiaryCount,
        distributionNote: data.distributionNote,
        distributionException: data.distributionException,
        remainingAfterDistribution: data.remainingAfterDistribution });
      if (existingRecordSnap.exists) {
        throw new HttpsError("already-exists",
          "Distribution was already recorded.");
      }
      const siblingBlocking = siblingsSnap.docs.some((d) =>
        d.id !== requestId &&
        ["approved", "scheduled", "collected", "noShow", "disputed"]
          .includes(str((d.data() as Doc).status)));
      const allocationsBlocking = allocationsSnap.docs.some((d) =>
        d.id !== requestId &&
        ["active", "collected"].includes(
          str((d.data() as Doc).status)));
      const allDelivered = !siblingBlocking && !allocationsBlocking;
      const now = FieldValue.serverTimestamp();
      if (allocationSnap.exists) {
        tx.update(db.collection("allocations").doc(requestId),
          { status: "delivered", updatedAt: now });
      } else {
        tx.set(db.collection("allocations").doc(requestId), {
          donationId, donorUid, ngoUid,
          reservedQuantity: num(req.requestedQuantity),
          collectedQuantity: collected, status: "delivered",
          createdAt: now, updatedAt: now });
      }
      tx.set(db.collection("distributionRecords").doc(requestId), {
        donationId, donorUid, ngoUid,
        quantityDistributed: dist.distributedQuantity,
        quantityRemaining: dist.remainingAfterDistribution,
        beneficiaryCount: dist.beneficiaryCount,
        distributionAt: now,
        exceptionReason: dist.distributionException ?? "",
        note: dist.distributionNote,
        createdAt: now, updatedAt: now });
      tx.update(requestRef, { status: "delivered",
        distributedQuantity: dist.distributedQuantity,
        beneficiaryCount: dist.beneficiaryCount,
        distributionNote: dist.distributionNote,
        remainingAfterDistribution: dist.remainingAfterDistribution,
        distributionException: dist.distributionException,
        deliveredAt: now, updatedAt: now });
      const c = storedCounters(donation);
      const donationStatus = writeDonationCounters(
        tx, donationRef, donation, c,
        { allDelivered, closedByExpiry: donation.expiredAt != null });
      writeEvent(tx, { donationId, requestId, donorUid, ngoUid, actor,
        eventType: "donationDelivered",
        description: "Distribution recorded.",
        fromStatus: str(donation.status) as DonationStatus,
        toStatus: donationStatus,
        requestFromStatus: from, requestToStatus: "delivered",
        reason: dist.distributionNote,
        quantity: dist.distributedQuantity });
      writeAudit(tx, actor, "donationDelivered", requestId, "",
        { distributedQuantity: dist.distributedQuantity,
          beneficiaryCount: dist.beneficiaryCount });
      notify(tx, donorUid, actor, "donationDelivered",
        "Donation delivered",
        "The NGO recorded distribution of your donation.",
        donationId, requestId);
      return { requestId, status: "delivered", donationStatus };
    });
  });
});

/**
 * DEC-04 expiry sweep (scheduled, every 15 minutes — requires
 * Blaze/Cloud Scheduler at deploy time). Mirrors the Dart
 * `_expireDue`: pending requests expire holding nothing;
 * approved/scheduled/no-show allocations are released (allocated
 * and reserved both drop; refused/collected quantity stays
 * allocated); collected work continues to distribution; disputed
 * stays disputed. The donation records `expiredAt` and becomes
 * expired, or collected/completed when part was already
 * collected. Events/notifications carry actorRole "System",
 * actorName "FoodLink", actorUid null (no triggering user —
 * unlike the client path, where actorUid is the triggering
 * user's uid); the admin notification is role-addressed
 * (recipientUid null, recipientRole "Admin") and only sent when
 * approved pickups were closed. Idempotent: a donation with
 * `expiredAt` already set, or in a final status, is skipped and
 * a re-run writes nothing.
 */
export const expireDonations = onSchedule("every 15 minutes", async () => {
  const nowMs = Date.now();
  const due = await db.collection("donations")
    .where("safeUseDeadline", "<", Timestamp.fromMillis(nowMs))
    .limit(100).get();
  const system: Actor = { uid: null, role: "System", name: "FoodLink" };
  for (const dueDoc of due.docs) {
    const donationId = dueDoc.id;
    try {
      await db.runTransaction(async (tx) => {
        const donationRef = db.collection("donations").doc(donationId);
        const [donationSnap, requestsSnap, allocationsSnap] =
          await Promise.all([
            tx.get(donationRef),
            tx.get(db.collection("pickupRequests")
              .where("donationId", "==", donationId)),
            tx.get(db.collection("allocations")
              .where("donationId", "==", donationId)),
          ]);
        if (!donationSnap.exists) return;
        const donation = donationSnap.data() as Doc;
        if (donation.expiredAt != null) return;
        const deadlineMs = toMs(donation.safeUseDeadline) ?? 0;
        if (!isDonationExpirable(str(donation.status) as DonationStatus,
            nowMs, deadlineMs)) return;
        const donorUid = str(donation.donorUid);
        const pendingWhy =
          "The donation passed its safe-use deadline.";
        const pickupWhy = "Not collected before the safe-use " +
          "deadline; the reservation was released.";
        const now = FieldValue.serverTimestamp();
        const activeAllocations = new Map(allocationsSnap.docs
          .filter((d) => str((d.data() as Doc).status) === "active")
          .map((d) => [d.id, d.data() as Doc]));
        const expirable = requestsSnap.docs.filter((d) =>
          isRequestExpirable(str((d.data() as Doc).status) as RequestStatus,
            nowMs, deadlineMs));
        const [markerSnaps, lockSnaps] = await Promise.all([
          Promise.all(expirable.map((d) =>
            tx.get(approvedNgoRef(donationId,
              str((d.data() as Doc).ngoUid))))),
          Promise.all(expirable.map((d) =>
            tx.get(lockRef(donationId,
              str((d.data() as Doc).ngoUid))))),
        ]);
        let releasedReserved = 0;
        let releasedAllocated = 0;
        let closedPickups = 0;
        for (const [index, reqDoc] of expirable.entries()) {
          const req = reqDoc.data() as Doc;
          const from = str(req.status) as RequestStatus;
          const pending = from === "pending";
          const ngoUid = str(req.ngoUid);
          const allocation = activeAllocations.get(reqDoc.id);
          if (allocation) {
            closedPickups++;
            releasedReserved += num(allocation.reservedQuantity);
            releasedAllocated += donation.divisible === true
              ? num(req.requestedQuantity)
              : num(donation.totalQuantity);
            tx.update(db.collection("allocations").doc(reqDoc.id),
              { status: "released", updatedAt: now });
          }
          const reason = pending ? pendingWhy : pickupWhy;
          tx.update(reqDoc.ref, { status: "expired", reason,
            expiredAt: now, rescheduleProposal: null, updatedAt: now });
          writeLock(tx, donationId, donorUid, ngoUid, reqDoc.id,
            "released",
            lockSnaps[index].exists
              ? lockSnaps[index].data() as Doc : null);
          if (markerSnaps[index].exists) {
            writeMarker(tx, donationId, ngoUid, reqDoc.id, false,
              markerSnaps[index].data() as Doc);
          }
          const eventType = pending
            ? "requestExpired" : "pickupExpired";
          writeEvent(tx, { donationId, requestId: reqDoc.id, donorUid,
            ngoUid, actor: system, eventType,
            description: pending
              ? "Pickup request expired at the safe-use deadline."
              : "Approved pickup expired before collection.",
            fromStatus: str(donation.status) as DonationStatus,
            toStatus: str(donation.status) as DonationStatus,
            requestFromStatus: from, requestToStatus: "expired",
            reason, quantity: num(req.requestedQuantity) });
          writeAudit(tx, system, eventType, reqDoc.id, reason);
          notify(tx, ngoUid, system, eventType,
            pending ? "Request expired" : "Pickup expired",
            pending
              ? "Your request expired because the food passed " +
                "its safe-use deadline."
              : "Your approved pickup expired because it was not " +
                "collected before the safe-use deadline.",
            donationId, reqDoc.id);
        }
        const c = storedCounters(donation);
        const siblingBlocking = requestsSnap.docs.some((d) =>
          ["approved", "scheduled", "collected", "noShow", "disputed"]
            .includes(str((d.data() as Doc).status)) &&
          !expirable.some((e) => e.id === d.id));
        const donationStatus = writeDonationCounters(
          tx, donationRef, donation, {
            allocated: c.allocated - releasedAllocated,
            reserved: c.reserved - releasedReserved,
            collected: c.collected },
          { expiring: true, allDelivered: !siblingBlocking },
          { expiredAt: now });
        writeEvent(tx, { donationId, requestId: "", donorUid, ngoUid: "",
          actor: system, eventType: "donationExpired",
          description: "Listing expired at its safe-use deadline.",
          fromStatus: str(donation.status) as DonationStatus,
          toStatus: donationStatus, reason: pendingWhy });
        writeAudit(tx, system, "donationExpired", donationId,
          pendingWhy, {}, "donation");
        notify(tx, donorUid, system, "donationExpired",
          "Donation expired",
          closedPickups === 0
            ? "Your donation passed its safe-use deadline and is " +
              "no longer shown to NGOs."
            : "Your donation passed its safe-use deadline. " +
              "Uncollected pickups were closed.",
          donationId, "");
        if (closedPickups > 0) {
          notifyAdmins(tx, system, "pickupExpired",
            "Pickups expired",
            "A donation passed its safe-use deadline with " +
            "uncollected pickups.",
            donationId, "");
        }
      });
    } catch (error) {
      console.error(`expireDonations: ${donationId} failed`, error);
    }
  }
});
