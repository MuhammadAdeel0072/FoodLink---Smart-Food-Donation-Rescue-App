/**
 * FoodLink trusted Cloud Functions (Phase 4, DEC-10 / DEC-06).
 *
 * These are the ONLY writers of the trusted fields. Clients can
 * never write `users/{uid}.role`, `accountStatus`, `emailVerified`
 * or `ngoProfiles/{uid}.verificationStatus` — `firestore.rules`
 * denies it, and the app has no API for it. Everything below runs
 * with the Admin SDK, which bypasses the rules, and re-checks the
 * caller's authority from the trusted role document, account
 * status, Auth disabled/revocation state and custom claim
 * (Phase 8 — never a role the client supplies).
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
 * - `syncEmailVerified` — refreshes the caller's
 *   `users/{uid}.emailVerified` mirror from their Auth record
 *   (token UID only; no payload value is ever trusted).
 * Every writer that changes role / accountStatus /
 * verificationStatus (`completeRegistration`,
 * `reviewNGOVerification`, `setAccountStatus`, `provisionAdmin`)
 * re-mirrors the FULL claims object `{role, accountStatus,
 * verificationStatus}` from the source documents afterwards —
 * `setCustomUserClaims` overwrites the whole object, so a partial
 * write would drop the other keys (see `buildCustomClaims`).
 * Phase 6 adds the pickup workflow: `submitPickupRequest`,
 * `decidePickupRequest`, `confirmPickup`, `cancelPickupRequest`,
 * `confirmHandover`, `confirmCollection`, `refuseCollection`,
 * `recordDistribution` (callable) and `expireDonations`
 * (scheduled, every 15 minutes). Phase 9 adds trusted push
 * delivery: `sendPushForNotification` (Firestore trigger on the
 * in-app notifications document — the one event source),
 * `cleanupDeviceToken` (a device token belongs to one user) and
 * `pruneDeviceTokens` (scheduled stale-token pruning). No client
 * can send a push or name a recipient. See
 * docs/firebase/notifications.md. Document shapes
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
 * Runtime: Node 22 (locked firebase-admin 14.6.0 requires >= 22).
 * PROVISIONAL (DEC-09 still pending): TypeScript and the region
 * (asia-south1, centralised in the one `setGlobalOptions` call
 * below — the client provisioner defaults to it; change that one
 * line once the Firestore/bucket location is confirmed in the
 * Console, and construct the client provisioner with the same
 * region) are not final owner decisions.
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
import { onDocumentCreated } from
  "firebase-functions/v2/firestore";
import { setGlobalOptions } from "firebase-functions/v2";
import { defineSecret } from "firebase-functions/params";
import { getMessaging } from "firebase-admin/messaging";
import {
  parseRequestedRole,
  canonicalRoleLabel,
  parseVerificationDecision,
  parseAccountStatus,
  validateVerificationDecision,
  validateNgoReviewTarget,
  validateAccountStatusChange,
  validateAdminAuthority,
  validateRegistrationInput,
  planCompleteRegistration,
  validateAdminPassword,
  planProvisionAdmin,
  validateBoundedText,
  validatePickupPrivateDetails,
  effectiveFailedCodeAttempts,
  expirableDonationStatuses,
  expiryChunkSize,
  expiryPageSize,
  expiryMaxPages,
  maxDisplayNameLength,
  maxDonationNameLength,
  maxNgoContactLength,
  maxOrganizationNameLength,
  maxPhoneLength,
  requireOwnerUid,
  buildCustomClaims,
  planSyncEmailVerified,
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
  planPushDelivery,
  buildPushPayload,
  isInvalidTokenError,
  isStaleDeviceToken,
  planDeviceTokenCleanup,
  type PushNotificationDoc,
  type DonationStatus,
  type DonationWindow,
  type RequestStatus,
  type VerificationState,
} from "./validation";

initializeApp();

// PROVISIONAL region (DEC-09 pending Firestore/bucket location
// check in the Console): asia-south1, matching the client
// provisioner's default. This one line is the only place the
// region is named; every function inherits it.
setGlobalOptions({ region: "asia-south1" });

// Owner UID for `provisionAdmin`. 2nd gen: the secret must be
// BOTH set (`firebase functions:secrets:set OWNER_UID`) AND bound
// here + in the function's `secrets: [...]` option, or it never
// reaches the runtime. Read via `.value()` inside the handler
// only — never at module scope, never logged.
const ownerUidSecret = defineSecret("OWNER_UID");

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
 * Re-mirrors the FULL custom-claims object
 * `{role, accountStatus, verificationStatus}` for [uid], computed
 * fresh from the source-of-truth documents (`users/{uid}` +
 * `ngoProfiles/{uid}`) after the writer's transaction commits.
 * `setCustomUserClaims` overwrites the whole object, so this is
 * the only claims write in the codebase and it always writes all
 * three keys — a suspension cannot drop role/verification, an NGO
 * approval cannot drop role/accountStatus. Callers must already
 * have committed the document change; a failure here propagates
 * (documents remain authoritative and the claim is repaired by
 * repeating an idempotent writer or the owner backfill — README).
 */
async function mirrorCustomClaims(uid: string): Promise<void> {
  const [userSnap, ngoSnap] = await Promise.all([
    db.collection("users").doc(uid).get(),
    db.collection("ngoProfiles").doc(uid).get(),
  ]);
  const user = userSnap.data() as Record<string, unknown> | undefined;
  const ngo = ngoSnap.data() as Record<string, unknown> | undefined;
  const claims = buildCustomClaims({
    role: user?.role,
    accountStatus: user?.accountStatus,
    verificationStatus: ngo?.verificationStatus,
  });
  await auth.setCustomUserClaims(uid, { ...claims });
}

/**
 * Requires the caller to be an administrator (Phase 8): the
 * trusted role document must say Admin AND accountStatus active,
 * the Auth user must not be disabled, a disagreeing custom claim
 * fails closed, and a token issued before the last revocation is
 * refused. Claim-only or document-only authority is not enough
 * when the other source contradicts it.
 */
async function requireAdmin(
  uid: string, tokenAuthTimeSec?: number | null): Promise<void> {
  const [user, doc] = await Promise.all([
    auth.getUser(uid),
    db.collection("users").doc(uid).get(),
  ]);
  const claims = (user.customClaims ?? {}) as Record<string, unknown>;
  const data = doc.data() as Record<string, unknown> | undefined;
  const revokedMs = user.tokensValidAfterTime
    ? Date.parse(user.tokensValidAfterTime) : null;
  try {
    validateAdminAuthority({
      claimRole: claims.role,
      documentRole: data?.role,
      accountStatus: data?.accountStatus,
      authDisabled: user.disabled,
      tokenAuthTimeSec: tokenAuthTimeSec ?? null,
      tokensValidAfterMs:
        revokedMs != null && !Number.isNaN(revokedMs) ? revokedMs : null,
    });
  } catch (error) {
    throw toHttpsError(error);
  }
}

/** auth_time (seconds) from a callable request token, if present. */
function tokenAuthTime(request: {
  auth?: { token?: Record<string, unknown> } | null;
}): number | null {
  const v = request.auth?.token?.auth_time;
  return typeof v === "number" && Number.isFinite(v) ? v : null;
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
    const profile = validateRegistrationInput({
      role: requested,
      displayName: data.displayName,
      phone: data.phone,
      donorType: data.donorType,
    });

    const userRef = db.collection("users").doc(uid);
    const ngoRef = db.collection("ngoProfiles").doc(uid);
    const now = FieldValue.serverTimestamp();
    const fbUser = await auth.getUser(uid);

    const plan = await db.runTransaction(async (tx) => {
      const [existing, existingNgo] = await Promise.all([
        tx.get(userRef), tx.get(ngoRef)]);
      const existingData = existing.data() as
        Record<string, unknown> | undefined;
      const ngoData = existingNgo.data() as
        Record<string, unknown> | undefined;
      // Preserve a prior suspension / NGO verification state; a
      // disabled Auth account without a matching suspension is
      // refused. createdAt is never overwritten.
      const plan = planCompleteRegistration({
        role: requested,
        existingRole: existingData?.role,
        existingAccountStatus: existingData?.accountStatus,
        existingVerificationStatus: ngoData?.verificationStatus,
        authDisabled: fbUser.disabled,
      });
      tx.set(
        userRef,
        {
          displayName: profile.displayName,
          phone: profile.phone,
          email: fbUser.email ?? "",
          role: label,
          accountStatus: plan.accountStatus,
          emailVerified: fbUser.emailVerified,
          donorType: profile.donorType,
          ...(existingData?.createdAt == null
            ? { createdAt: now } : {}),
          updatedAt: now,
        },
        { merge: true },
      );
      if (requested === "ngo") {
        tx.set(
          ngoRef,
          {
            organizationName: profile.displayName,
            phone: profile.phone,
            verificationStatus: plan.verificationStatus,
            ...(ngoData?.createdAt == null
              ? { createdAt: now } : {}),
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
        metadata: { accountStatus: plan.accountStatus },
      });
      return plan;
    });

    // A pre-suspended account stays disabled with tokens revoked;
    // registration never reactivates it.
    if (plan.enforceDisabled) {
      await auth.updateUser(uid, { disabled: true });
      await auth.revokeRefreshTokens(uid);
    }
    // Outside the transaction: if this fails after the documents
    // committed, the role is still authoritative in the document
    // (the client and requireAdmin both read it), and the claims
    // are repaired by the next trusted write or the backfill.
    // Full merged claims (preserved suspension/verification
    // included), never a role-only overwrite.
    await mirrorCustomClaims(uid);
    return { uid, role: label, accountStatus: plan.accountStatus };
  });
});

/**
 * Refreshes the caller's `users/{uid}.emailVerified` mirror from
 * their Firebase Auth record (the authoritative source the
 * donor-approval rules ultimately trust via the mirror).
 *
 * Contract: request `{}` — the UID comes from the Auth token and
 * the value from the Admin SDK Auth record; the request payload
 * is never read, so no client-supplied UID or boolean can be
 * trusted or forged. Returns `{uid, emailVerified}`.
 * `unauthenticated` when signed out, `not-found` when no profile
 * document exists yet (provisioning has not run — this path never
 * creates one). Idempotent; safe to call on every sign-in.
 */
export const syncEmailVerified = onCall(async (request) => {
  return guard(async () => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in to sync email verification.",
      );
    }
    const uid = request.auth.uid;
    const userRef = db.collection("users").doc(uid);
    const [fbUser, profile] = await Promise.all([
      auth.getUser(uid),
      userRef.get(),
    ]);
    const plan = planSyncEmailVerified({
      callerUid: uid,
      profileExists: profile.exists,
      authEmailVerified: fbUser.emailVerified,
    });
    await userRef.update({
      emailVerified: plan.emailVerified,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { uid: plan.uid, emailVerified: plan.emailVerified };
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
    await requireAdmin(request.auth.uid, tokenAuthTime(request));
    const data = (request.data ?? {}) as Record<string, unknown>;
    const ngoUid = requiredString(data.ngoUid, "An NGO is required.");
    const decision = parseVerificationDecision(data.decision);
    const profileRef = db.collection("ngoProfiles").doc(ngoUid);
    const userRef = db.collection("users").doc(ngoUid);
    const now = FieldValue.serverTimestamp();

    await db.runTransaction(async (tx) => {
      const [snap, userSnap] = await Promise.all([
        tx.get(profileRef), tx.get(userRef)]);
      if (!snap.exists) {
        throw new HttpsError("not-found", "NGO profile not found.");
      }
      // The target must be an NGO account (not merely own a stray
      // ngoProfiles document); granting verification additionally
      // requires the account to be active.
      validateNgoReviewTarget({
        role: userSnap.data()?.role,
        accountStatus: userSnap.data()?.accountStatus,
        decision,
      });
      const from = snap.data()?.verificationStatus as
        | VerificationState
        | undefined;
      const reason = validateVerificationDecision(
        from ?? "notSubmitted",
        decision,
        data.reason ?? "",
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
        decisionReason: reason,
      });
      // Phase 9: the in-app record is the push event source;
      // generic text only, the reason stays in the audit log.
      notify(tx, ngoUid,
        { uid: request.auth?.uid ?? "", role: "Admin", name: "" },
        "verificationDecision",
        decision === "verified"
          ? "Verification approved"
          : decision === "rejected"
            ? "Verification not approved"
            : "Verification suspended",
        decision === "verified"
          ? "Your organisation is verified. You can now request donations."
          : "Open Verification to see the reason" +
            (decision === "rejected" ? " and resubmit." : "."),
        "", "");
      tx.set(db.collection("auditLogs").doc(), {
        actorUid: request.auth?.uid ?? "",
        actorRole: "Admin",
        action: "verificationReviewed",
        entityType: "verification",
        entityId: ngoUid,
        timestamp: now,
        reason,
        metadata: { decision },
      });
    });
    // Full merged claims from the committed documents: the new
    // verificationStatus lands without dropping role/accountStatus
    // (a restrictive decision on a suspended NGO mirrors
    // accountStatus "suspended" too).
    await mirrorCustomClaims(ngoUid);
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
    const data = (request.data ?? {}) as Record<string, unknown>;
    const targetUid = requiredString(data.uid, "An account is required.");
    // Strict enum + reason, validated before any write — an
    // invalid status is refused, never coerced then stored raw.
    const status = parseAccountStatus(data.status);
    const reason = validateReason(data.reason, true);
    await requireAdmin(callerUid, tokenAuthTime(request));
    const now = FieldValue.serverTimestamp();
    const userRef = db.collection("users").doc(targetUid);

    // Target and the active-admin set are re-read INSIDE the
    // transaction, so concurrent suspensions contend and retry
    // against fresh counts: the last-Admin and self-suspension
    // guards cannot be raced past.
    const alreadyInState = await db.runTransaction(async (tx) => {
      const [targetDoc, admins] = await Promise.all([
        tx.get(userRef),
        tx.get(db.collection("users")
          .where("role", "==", "Admin")
          .where("accountStatus", "==", "active")),
      ]);
      if (!targetDoc.exists) {
        throw new HttpsError("not-found", "Account not found.");
      }
      const target = targetDoc.data() as Record<string, unknown>;
      if (target.accountStatus === status) {
        // Idempotent repair: the document already holds the
        // requested state (e.g. a prior Auth sync failed); the
        // Auth sync below re-runs and no duplicate audit is cut.
        return true;
      }
      validateAccountStatusChange({
        targetUid,
        callerUid,
        targetRole: typeof target.role === "string" ? target.role : "",
        targetStatus: target.accountStatus as string,
        newStatus: status,
        activeAdminCount: admins.docs.filter(
          (doc) => doc.id !== targetUid).length,
        reason,
      });
      tx.update(userRef, { accountStatus: status, updatedAt: now });
      // Phase 9: account-status outcome notification (generic
      // text; the reason stays in the audit log). Push delivery
      // lets this type reach a suspended account.
      notify(tx, targetUid,
        { uid: callerUid, role: "Admin", name: "" },
        "accountStatusChanged",
        status === "suspended"
          ? "Account suspended" : "Account reactivated",
        status === "suspended"
          ? "Your account has been suspended. Contact support for help."
          : "Your account is active again.",
        "", "");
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
        reason,
        metadata: {},
      });
      return false;
    });

    // Document first (it is what rules/Functions enforce), then
    // the Auth mirror; a failure here is repaired by repeating
    // the same call, which lands in the idempotent path above.
    if (status === "suspended") {
      await auth.updateUser(targetUid, { disabled: true });
      await auth.revokeRefreshTokens(targetUid);
    } else {
      await auth.updateUser(targetUid, { disabled: false });
    }
    // Full merged claims from the committed documents, on both the
    // change and idempotent-repair paths: the new accountStatus
    // lands without dropping role/verificationStatus.
    await mirrorCustomClaims(targetUid);
    return { uid: targetUid, accountStatus: status,
      idempotent: alreadyInState };
  });
});

/**
 * Owner-only administrator provisioning (DEC-06 Option B).
 *
 * Only the project owner may call this: the caller's UID must equal
 * the `OWNER_UID` secret, bound via `defineSecret` +
 * `secrets: [ownerUidSecret]` below (2nd gen — set it with
 * `firebase functions:secrets:set OWNER_UID`, never commit the
 * value; `secrets:set` alone, without this binding, never reaches
 * the runtime). An existing account with the email is promoted to
 * Admin; a new one is created with the supplied password (at
 * least 8 characters) and then given the Admin role and claims.
 * Either way the provisioning is audited; provisioning an account
 * that is already an active Admin is idempotent (claims
 * re-mirrored as repair, no duplicate audit entry).
 */
export const provisionAdmin = onCall(
  { secrets: [ownerUidSecret] },
  async (request) => {
  return guard(async () => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in to provision admins.");
    }
    let configuredOwnerUid: string | undefined;
    try {
      configuredOwnerUid = ownerUidSecret.value() || undefined;
    } catch {
      // Secret unset/unavailable in this environment (e.g. local
      // emulator without .secret.local): treated as unconfigured,
      // which requireOwnerUid refuses as failed-precondition.
      configuredOwnerUid = undefined;
    }
    requireOwnerUid(request.auth.uid, configuredOwnerUid);
    const owner = await auth.getUser(request.auth.uid);
    if (owner.disabled) {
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
    if (email.length > 254 ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new ValidationError(
        "invalid-argument",
        "Please enter a valid email address.",
      );
    }
    const displayName = validateBoundedText(
      data.displayName ?? "", "A name", maxDisplayNameLength, false);
    const phone = validateBoundedText(
      data.phone ?? "", "Phone number", maxPhoneLength, false);
    // A supplied password is validated up front even if the
    // account turns out to exist, so a weak one is never silently
    // accepted as the intended creation password.
    const suppliedPassword = data.password == null ||
        data.password === ""
      ? null : validateAdminPassword(data.password);

    let userRecord: UserRecord;
    let created = false;
    try {
      userRecord = await auth.getUserByEmail(email);
    } catch (error) {
      const code = (error as { code?: string }).code;
      if (code !== "auth/user-not-found") throw error;
      if (suppliedPassword === null) {
        throw new ValidationError(
          "invalid-argument",
          "A password of at least 8 characters with a letter and " +
            "a number is required to create the administrator account.",
        );
      }
      if (displayName === "") {
        throw new ValidationError(
          "invalid-argument",
          "A name is required to create the administrator account.");
      }
      userRecord = await auth.createUser({
        email,
        password: suppliedPassword,
        displayName,
      });
      created = true;
    }

    const now = FieldValue.serverTimestamp();
    const userRef = db.collection("users").doc(userRecord.uid);
    // Role document + audit in one transaction. Provisioning a
    // suspended/disabled account is refused rather than silently
    // reactivating it; createdAt and unsupplied profile fields
    // are preserved. If the transaction fails after createUser,
    // the orphan Auth account has no role and a retry promotes it
    // through this same path (Auth + Firestore cannot commit
    // atomically together).
    const provisionPlan = await db.runTransaction(async (tx) => {
      const existing = await tx.get(userRef);
      const existingData = existing.data() as
        Record<string, unknown> | undefined;
      const plan = planProvisionAdmin({
        created,
        existingRole: existingData?.role,
        existingAccountStatus: existingData?.accountStatus,
        authDisabled: userRecord.disabled,
      });
      if (plan.alreadyAdmin) {
        // Idempotent duplicate: already an active Admin — no
        // profile rewrite, no duplicate audit entry. The claims
        // re-mirror below still runs as repair.
        return plan;
      }
      const name = displayName !== "" ? displayName
        : (typeof existingData?.displayName === "string" &&
            existingData.displayName !== ""
          ? existingData.displayName
          : (userRecord.displayName ?? ""));
      if (name === "" || name.length > maxDisplayNameLength) {
        throw new ValidationError(
          "invalid-argument",
          "A name is required to provision the administrator account.");
      }
      tx.set(
        userRef,
        {
          displayName: name,
          phone: phone !== "" ? phone
            : (typeof existingData?.phone === "string"
              ? existingData.phone : ""),
          email,
          role: "Admin",
          accountStatus: "active",
          emailVerified: userRecord.emailVerified,
          donorType: "",
          ...(plan.preserveCreatedAt &&
              existingData?.createdAt != null
            ? {} : { createdAt: now }),
          updatedAt: now,
        },
        { merge: true },
      );
      tx.set(db.collection("auditLogs").doc(), {
        actorUid: request.auth?.uid ?? "",
        actorRole: "Admin",
        action: created ? "adminAccountCreated" : "adminAccountPromoted",
        entityType: "user",
        entityId: userRecord.uid,
        timestamp: now,
        reason: "",
        metadata: {},
      });
      return plan;
    });
    // Full merged claims after the document (the source of truth);
    // a failure leaves a document-admin requireAdmin still accepts
    // and an idempotent retry re-mirrors. verificationStatus
    // mirrors as null for Admin even if a stray ngoProfiles
    // document exists.
    await mirrorCustomClaims(userRecord.uid);
    return { uid: userRecord.uid, role: "Admin", created,
      alreadyAdmin: provisionPlan.alreadyAdmin };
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
    justRefused?: boolean; preserveStatus?: boolean;
    justCollected?: boolean; expiring?: boolean } = {},
  extra: Doc = {}): DonationStatus {
  const total = num(donation.totalQuantity);
  const derived = deriveDonationCounters(total, counters.allocated,
    counters.reserved, counters.collected);
  const status = flags.preserveStatus
    ? str(donation.status) as DonationStatus
    : deriveDonationStatus({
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
        authDisabled: fbUser.disabled,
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
      const ngoName = validateBoundedText(
        str((ngoSnap.data() as Doc | undefined)?.organizationName) ||
          actor.name,
        "NGO name", maxOrganizationNameLength, true);
      validateBoundedText(str(donation.foodName), "Donation name",
        maxDonationNameLength, true);
      const phone = str(userDoc?.phone).trim();
      const email = str(userDoc?.email).trim() || (fbUser.email ?? "");
      const ngoContact = validateBoundedText(
        phone === "" ? email : `${email} • ${phone}`,
        "NGO contact", maxNgoContactLength, false);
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
        authDisabled: ngoAuth.disabled,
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
    const instructionsInput = str(data.pickupInstructions).trim();
    if (instructionsInput === "") {
      throw new ValidationError("invalid-argument",
        "Please add the pickup address and instructions for the NGO.");
    }
    // NGO identity for the Auth recheck comes from the stored
    // request (re-read and re-verified inside the transaction).
    const preSnap = await db.collection("pickupRequests").doc(requestId).get();
    if (!preSnap.exists) {
      throw new HttpsError("not-found", "Pickup request not found.");
    }
    const preNgoUid = str((preSnap.data() as Doc).ngoUid);
    const [ngoAuth, callerAuth] = await Promise.all([
      auth.getUser(preNgoUid), auth.getUser(callerUid)]);
    const nowMs = Date.now();
    return db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      if (ngoUid !== preNgoUid) {
        throw new HttpsError("failed-precondition",
          "This pickup request changed; please retry.");
      }
      const [callerSnap, ngoUserSnap, ngoProfileSnap, allocationSnap,
        privateSnap, attemptsSnap, donationPrivateSnap, markerSnap] =
        await Promise.all([
        tx.get(db.collection("users").doc(callerUid)),
        tx.get(db.collection("users").doc(ngoUid)),
        tx.get(db.collection("ngoProfiles").doc(ngoUid)),
        tx.get(db.collection("allocations").doc(requestId)),
        tx.get(db.collection("pickupRequestPrivate").doc(requestId)),
        tx.get(db.collection("pickupCodeAttempts").doc(requestId)),
        tx.get(db.collection("donationPrivate").doc(donationId)),
        tx.get(approvedNgoRef(donationId, ngoUid)),
      ]);
      const actor = actorFrom(callerUid, callerSnap.data() as Doc | undefined);
      if (callerAuth.disabled ||
          str((callerSnap.data() as Doc | undefined)?.accountStatus) !==
          "active") {
        throw new HttpsError("permission-denied",
          "This account is not active.");
      }
      if (actor.role !== "Donor" || callerUid !== donorUid) {
        throw new HttpsError("permission-denied",
          "Only the donor on this pickup can confirm it.");
      }
      // Recheck NGO eligibility at confirm time: an NGO suspended
      // or unverified after approval gets no private address/code.
      validatePickupEligibility({
        role: str((ngoUserSnap.data() as Doc | undefined)?.role),
        accountStatus:
          str((ngoUserSnap.data() as Doc | undefined)?.accountStatus),
        emailVerified: ngoAuth.emailVerified,
        authDisabled: ngoAuth.disabled,
        ngoVerificationStatus:
          str((ngoProfileSnap.data() as Doc | undefined)
            ?.verificationStatus),
        ngoUid, donorUid });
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
      // Failed attempts survive rescheduling on BOTH records: the
      // effective count is the max across the two documents.
      const failedAttempts = effectiveFailedCodeAttempts(
        priv?.failedCodeAttempts,
        attemptsSnap.exists
          ? (attemptsSnap.data() as Doc).attemptCount : null);
      const callerDoc = callerSnap.data() as Doc | undefined;
      const details = validatePickupPrivateDetails({
        exactAddress: str(data.exactAddress).trim() || instructionsInput,
        pickupInstructions: instructionsInput,
        donorContact: str(data.donorContact).trim() ||
          str(callerDoc?.phone).trim() || str(callerDoc?.email).trim(),
      });
      const now = FieldValue.serverTimestamp();
      tx.update(requestRef, { status: "scheduled",
        confirmedPickupTime: Timestamp.fromMillis(confirmedMs),
        updatedAt: now });
      tx.set(db.collection("donationPrivate").doc(donationId), {
        donorUid, exactAddress: details.exactAddress,
        pickupInstructions: details.pickupInstructions,
        donorContact: details.donorContact,
        createdAt: (donationPrivateSnap.exists
          ? (donationPrivateSnap.data() as Doc).createdAt : undefined)
          ?? now,
        updatedAt: now });
      tx.set(db.collection("pickupRequestPrivate").doc(requestId), {
        donationId, donorUid, ngoUid, pickupCode,
        failedCodeAttempts: Math.min(5, failedAttempts),
        pickupInstructions: details.pickupInstructions,
        createdAt: priv?.createdAt ?? now, updatedAt: now });
      if (attemptsSnap.exists || failedAttempts > 0) {
        const prior = attemptsSnap.exists
          ? attemptsSnap.data() as Doc : null;
        tx.set(db.collection("pickupCodeAttempts").doc(requestId), {
          donationId, donorUid, ngoUid,
          attemptedCode: str(prior?.attemptedCode),
          attemptCount: Math.min(5, failedAttempts),
          updatedAt: now });
      }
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
    const callerAuth = await auth.getUser(callerUid);

    const outcome = await db.runTransaction(async (tx) => {
      const { requestRef, request: req, donationRef, donationId, donation } =
        await loadRequestDonation(tx, requestId);
      const donorUid = str(req.donorUid);
      const ngoUid = str(req.ngoUid);
      const [callerSnap, ngoProfileSnap, allocationSnap, privateSnap,
        attemptsSnap, markerSnap, lockSnap] = await Promise.all([
          tx.get(db.collection("users").doc(callerUid)),
          tx.get(db.collection("ngoProfiles").doc(ngoUid)),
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
      // Recheck NGO eligibility at collect time (trusted role,
      // active account, verified NGO, verified email, not
      // disabled): suspension/unverification after scheduling
      // stops the handover.
      validatePickupEligibility({
        role: actor.role,
        accountStatus:
          str((callerSnap.data() as Doc | undefined)?.accountStatus),
        emailVerified: callerAuth.emailVerified,
        authDisabled: callerAuth.disabled,
        ngoVerificationStatus:
          str((ngoProfileSnap.data() as Doc | undefined)
            ?.verificationStatus),
        ngoUid, donorUid });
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
      // Single source of truth: guesses spent on the client path
      // (pickupCodeAttempts) and this path (pickupRequestPrivate)
      // draw from the same budget — the effective count is the
      // max of the two records, written back to both.
      const effectiveAttempts = effectiveFailedCodeAttempts(
        priv.failedCodeAttempts,
        attemptsSnap.exists
          ? (attemptsSnap.data() as Doc).attemptCount : null);
      const attempt = evaluateCollectionAttempt({
        pickupCode: data.pickupCode,
        expectedCode: str(priv.pickupCode),
        failedCodeAttempts: effectiveAttempts,
        donorConfirmedRecorded: donorConfirmed });
      const now = FieldValue.serverTimestamp();
      const enteredCode = str(data.pickupCode).trim().slice(0, 6);
      if (!attempt.ok) {
        // Commit the attempt increment, then refuse below. The
        // guessed code lives only in pickupCodeAttempts (the
        // Dart schema); events/audit carry counts only.
        tx.set(db.collection("pickupRequestPrivate").doc(requestId),
          { failedCodeAttempts: Math.min(5, attempt.failedCodeAttempts),
            updatedAt: now },
          { merge: true });
        tx.set(db.collection("pickupCodeAttempts").doc(requestId), {
          donationId, donorUid, ngoUid, attemptedCode: enteredCode,
          attemptCount: Math.min(5, attempt.failedCodeAttempts),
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
      // Collection clears the guessed code from the attempts
      // record (both handover methods); the count is preserved.
      if (attemptsSnap.exists || attempt.method === "pickupCode") {
        tx.set(db.collection("pickupCodeAttempts").doc(requestId), {
          donationId, donorUid, ngoUid, attemptedCode: "",
          attemptCount: Math.min(5, effectiveAttempts),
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
      // One-time code: clear it (and sync the attempt count) so
      // it can never be replayed.
      tx.set(db.collection("pickupRequestPrivate").doc(requestId),
        { pickupCode: "",
          failedCodeAttempts: Math.min(5, effectiveAttempts),
          updatedAt: now }, { merge: true });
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
 * `expiryFinalizedAt` already set is skipped and a re-run writes
 * nothing; a donation interrupted mid-chunking (expiredAt set,
 * not finalized) resumes where it stopped.
 */
export const expireDonations = onSchedule("every 15 minutes", async () => {
  const nowMs = Date.now();
  const system: Actor = { uid: null, role: "System", name: "FoodLink" };
  const pendingWhy = "The donation passed its safe-use deadline.";
  const pickupWhy = "Not collected before the safe-use " +
    "deadline; the reservation was released.";

  // One donation, expired in bounded chunks: each transaction
  // closes at most expiryChunkSize requests (<=7 writes each,
  // under Firestore's 500-write transaction cap), adjusting the
  // counters and stamping expiredAt on the first chunk so the
  // listing closes immediately. A final transaction derives the
  // closing status and stamps expiryFinalizedAt, so a crash
  // mid-chunking resumes on the next run without duplicating the
  // closing event/notification, and a finalized donation (even
  // one left partiallyCollected by a dispute) is never revisited.
  const expireOne = async (donationId: string): Promise<void> => {
    let closedPickups = 0;
    // Safety bound: 1000 chunks x 50 requests per donation/run.
    for (let chunk = 0; chunk < 1000; chunk++) {
      const step = await db.runTransaction(async (tx) => {
        const donationRef = db.collection("donations").doc(donationId);
        const donationSnap = await tx.get(donationRef);
        if (!donationSnap.exists) return { done: true, closed: 0 };
        const donation = donationSnap.data() as Doc;
        if (donation.expiryFinalizedAt != null) {
          return { done: true, closed: 0 };
        }
        const deadlineMs = toMs(donation.safeUseDeadline) ?? 0;
        if (nowMs <= deadlineMs) return { done: true, closed: 0 };
        const status = str(donation.status) as DonationStatus;
        const donorUid = str(donation.donorUid);
        const now = FieldValue.serverTimestamp();
        if (!isDonationExpirable(status, nowMs, deadlineMs)) {
          // Closed by another path (collected/completed/cancelled)
          // while chunking: finalize once, notifying only when
          // expiry had already closed the listing.
          if (donation.expiredAt != null) {
            tx.update(donationRef,
              { expiryFinalizedAt: now, updatedAt: now });
            if (status === "collected" || status === "completed") {
              writeEvent(tx, { donationId, requestId: "", donorUid,
                ngoUid: "", actor: system, eventType: "donationExpired",
                description: "Listing expired at its safe-use deadline.",
                fromStatus: status, toStatus: status, reason: pendingWhy });
              writeAudit(tx, system, "donationExpired", donationId,
                pendingWhy, {}, "donation");
              notify(tx, donorUid, system, "donationExpired",
                "Donation expired",
                "Your donation passed its safe-use deadline. " +
                "Uncollected pickups were closed.",
                donationId, "");
            }
          }
          return { done: true, closed: 0 };
        }
        const expirableSnap = await tx.get(
          db.collection("pickupRequests")
            .where("donationId", "==", donationId)
            .where("status", "in",
              ["pending", "approved", "scheduled", "noShow"])
            .limit(expiryChunkSize));
        const expirable = expirableSnap.docs.filter((d) =>
          isRequestExpirable(
            str((d.data() as Doc).status) as RequestStatus,
            nowMs, deadlineMs));
        if (expirable.length === 0) {
          // Finalize: no uncollected work remains. Collected /
          // disputed siblings keep the donation from completing.
          const blockingSnap = await tx.get(
            db.collection("pickupRequests")
              .where("donationId", "==", donationId)
              .where("status", "in",
                ["approved", "scheduled", "collected", "noShow",
                  "disputed"])
              .limit(1));
          const c = storedCounters(donation);
          const donationStatus = writeDonationCounters(
            tx, donationRef, donation, c,
            { expiring: true, allDelivered: blockingSnap.empty },
            { expiredAt: donation.expiredAt ?? now,
              expiryFinalizedAt: now });
          writeEvent(tx, { donationId, requestId: "", donorUid,
            ngoUid: "", actor: system, eventType: "donationExpired",
            description: "Listing expired at its safe-use deadline.",
            fromStatus: status, toStatus: donationStatus,
            reason: pendingWhy });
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
          return { done: true, closed: 0 };
        }
        const [allocationSnaps, markerSnaps, lockSnaps] =
          await Promise.all([
            Promise.all(expirable.map((d) =>
              tx.get(db.collection("allocations").doc(d.id)))),
            Promise.all(expirable.map((d) =>
              tx.get(approvedNgoRef(donationId,
                str((d.data() as Doc).ngoUid))))),
            Promise.all(expirable.map((d) =>
              tx.get(lockRef(donationId,
                str((d.data() as Doc).ngoUid))))),
          ]);
        let releasedReserved = 0;
        let releasedAllocated = 0;
        let closed = 0;
        for (const [index, reqDoc] of expirable.entries()) {
          const req = reqDoc.data() as Doc;
          const from = str(req.status) as RequestStatus;
          const pending = from === "pending";
          const ngoUid = str(req.ngoUid);
          const allocation = allocationSnaps[index].exists &&
              str((allocationSnaps[index].data() as Doc).status) ===
                "active"
            ? allocationSnaps[index].data() as Doc : null;
          if (allocation) {
            closed++;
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
            fromStatus: status, toStatus: status,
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
        writeDonationCounters(
          tx, donationRef, donation, {
            allocated: c.allocated - releasedAllocated,
            reserved: c.reserved - releasedReserved,
            collected: c.collected },
          { preserveStatus: true },
          { expiredAt: donation.expiredAt ?? now });
        return { done: false, closed };
      });
      closedPickups += step.closed;
      if (step.done) return;
    }
    console.error(
      `expireDonations: ${donationId} exceeded chunk bound; ` +
      "the next run resumes it.");
  };

  // Status-filtered, oldest-deadline-first pages: terminal
  // donations can never starve the sweep, and each run's work is
  // bounded (the next run continues where this one stopped).
  // Needs the composite index status + safeUseDeadline at deploy.
  let cursor: FirebaseFirestore.QueryDocumentSnapshot | null = null;
  for (let page = 0; page < expiryMaxPages; page++) {
    let query = db.collection("donations")
      .where("status", "in", [...expirableDonationStatuses])
      .where("safeUseDeadline", "<",
        Timestamp.fromMillis(nowMs))
      .orderBy("safeUseDeadline", "asc")
      .limit(expiryPageSize);
    if (cursor) query = query.startAfter(cursor);
    const due = await query.get();
    if (due.empty) return;
    cursor = due.docs[due.docs.length - 1];
    for (const dueDoc of due.docs) {
      try {
        await expireOne(dueDoc.id);
      } catch (error) {
        console.error(`expireDonations: ${dueDoc.id} failed`, error);
      }
    }
    if (due.size < expiryPageSize) return;
  }
});

/* ------------------------------------------------------------------ */
/* Phase 9 — trusted push delivery (FR-56). Source only: deploying  */
/* needs Blaze (DEC-05) + DEC-09. Until then NO push is delivered;  */
/* the in-app notifications document remains the durable record.    */
/* ------------------------------------------------------------------ */

/**
 * Sends one push per in-app notification document.
 *
 * Idempotency: the `pushDeliveries/{notificationId}` claim is
 * created in a transaction before any send; a duplicate trigger
 * (retry, replay) finds the claim and sends nothing. This is
 * at-most-once delivery by design — a crash after the claim loses
 * the push but never duplicates it, and the in-app record (the
 * durable history, FR-58) is unaffected.
 *
 * Recipients are resolved from trusted documents only: the direct
 * recipient's users/{uid} record, or every active Admin for a
 * role-addressed notification. The actor is never notified about
 * their own action. Invalid tokens reported by FCM are pruned.
 */
export const sendPushForNotification = onDocumentCreated(
  "notifications/{notificationId}",
  async (event) => {
    const notificationId = event.params.notificationId;
    const raw = event.data?.data() ?? {};
    const doc: PushNotificationDoc = {
      recipientUid: typeof raw.recipientUid === "string"
        ? raw.recipientUid : null,
      recipientRole: typeof raw.recipientRole === "string"
        ? raw.recipientRole : null,
      actorUid: typeof raw.actorUid === "string" ? raw.actorUid : null,
      type: str(raw.type),
      title: str(raw.title),
      body: str(raw.body),
      relatedDonationId: str(raw.relatedDonationId),
      relatedRequestId: str(raw.relatedRequestId),
    };

    const claimRef = db.collection("pushDeliveries").doc(notificationId);
    const claimed = await db.runTransaction(async (tx) => {
      const existing = await tx.get(claimRef);
      if (existing.exists) return false;
      tx.create(claimRef, {
        notificationId,
        type: doc.type,
        status: "claimed",
        claimedAt: FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (!claimed) return; // duplicate trigger: already handled

    try {
      const candidates = doc.recipientRole === "Admin"
        ? (await db.collection("users")
            .where("role", "==", "Admin").get()).docs.map((d) => ({
            uid: d.id,
            role: str(d.data().role),
            accountStatus: str(d.data().accountStatus),
          }))
        : doc.recipientUid
          ? await (async () => {
              const snap = await db.collection("users")
                .doc(doc.recipientUid as string).get();
              return snap.exists ? [{
                uid: snap.id,
                role: str(snap.data()?.role),
                accountStatus: str(snap.data()?.accountStatus),
              }] : [];
            })()
          : [];
      const plan = planPushDelivery(doc, candidates);
      if (plan.recipientUids.length === 0) {
        await claimRef.update({
          status: "skipped",
          skipReason: plan.skipReason,
          completedAt: FieldValue.serverTimestamp(),
        });
        return;
      }

      const payload = buildPushPayload(doc, notificationId);
      let tokenCount = 0;
      let successCount = 0;
      let failureCount = 0;
      let prunedCount = 0;
      for (const uid of plan.recipientUids) {
        const tokenDocs = await db.collection("deviceTokens")
          .where("uid", "==", uid).get();
        const entries = tokenDocs.docs
          .map((d) => ({ ref: d.ref, token: str(d.data().token) }))
          .filter((e) => e.token.length > 0);
        if (entries.length === 0) continue;
        tokenCount += entries.length;
        const response = await getMessaging().sendEachForMulticast({
          tokens: entries.map((e) => e.token),
          notification: payload.notification,
          data: payload.data,
          android: payload.android,
          apns: payload.apns,
        });
        successCount += response.successCount;
        failureCount += response.failureCount;
        // Prune tokens FCM reports as dead so they are never
        // retried; other failures stay for the next event.
        const deletions: Promise<unknown>[] = [];
        response.responses.forEach((r, i) => {
          if (!r.success && isInvalidTokenError(r.error?.code)) {
            deletions.push(entries[i].ref.delete());
            prunedCount++;
          }
        });
        await Promise.all(deletions);
      }
      await claimRef.update({
        status: tokenCount === 0 ? "no-tokens" : "sent",
        recipientCount: plan.recipientUids.length,
        tokenCount,
        successCount,
        failureCount,
        prunedCount,
        completedAt: FieldValue.serverTimestamp(),
      });
    } catch (error) {
      // The claim stands (no duplicate on retry); record the
      // failure for the owner instead of throwing into a retry
      // loop that could double-send to some recipients.
      console.error(
        `sendPushForNotification: ${notificationId} failed`, error);
      await claimRef.update({
        status: "failed",
        completedAt: FieldValue.serverTimestamp(),
      }).catch(() => undefined);
    }
  },
);

/**
 * A device token belongs to exactly one user. When a token is
 * (re)registered — a different user signing in on the same device,
 * or a registration race duplicating the document — every other
 * document holding that token is deleted, so the device only ever
 * receives the current user's pushes.
 */
export const cleanupDeviceToken = onDocumentCreated(
  "deviceTokens/{tokenDocId}",
  async (event) => {
    const token = str(event.data?.data().token);
    if (!token) return;
    const same = await db.collection("deviceTokens")
      .where("token", "==", token).get();
    const deleteIds = planDeviceTokenCleanup(
      same.docs.map((d) => ({
        id: d.id, uid: str(d.data().uid), token: str(d.data().token),
      })),
      event.params.tokenDocId,
    );
    await Promise.all(deleteIds.map((id) =>
      db.collection("deviceTokens").doc(id).delete()));
  },
);

/**
 * Weekly stale-token pruning: tokens untouched for
 * `deviceTokenStaleMs` (270 days) belong to uninstalled apps or
 * abandoned devices. Bounded pages; the next run continues.
 */
export const pruneDeviceTokens = onSchedule("0 3 * * 1", async () => {
  const nowMs = Date.now();
  let cursor: FirebaseFirestore.QueryDocumentSnapshot | null = null;
  for (let page = 0; page < expiryMaxPages; page++) {
    let query = db.collection("deviceTokens")
      .orderBy("updatedAt", "asc")
      .limit(expiryPageSize);
    if (cursor) query = query.startAfter(cursor);
    const snap = await query.get();
    if (snap.empty) return;
    cursor = snap.docs[snap.docs.length - 1];
    const deletions: Promise<unknown>[] = [];
    let sawFresh = false;
    for (const doc of snap.docs) {
      const updatedAt = doc.data().updatedAt as
        | FirebaseFirestore.Timestamp | undefined;
      if (isStaleDeviceToken(updatedAt?.toMillis() ?? null, nowMs)) {
        deletions.push(doc.ref.delete());
      } else {
        sawFresh = true;
      }
    }
    await Promise.all(deletions);
    if (!sawFresh && snap.size < expiryPageSize) return;
    if (sawFresh) return; // oldest-first: the rest are fresher
  }
});
