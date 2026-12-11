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
 *
 * NOT DEPLOYED. Deploying needs Blaze billing (DEC-05) and the
 * owner's explicit approval. See README.md for the deploy steps,
 * including the `OWNER_UID` secret `provisionAdmin` requires.
 *
 * PROVISIONAL (DEC-09 still pending): TypeScript, Node 20 and the
 * default region (us-central1) are the scaffold's defaults, not
 * owner decisions. Confirm DEC-09 before deploying.
 */

import { initializeApp } from "firebase-admin/app";
import { getAuth, type UserRecord } from "firebase-admin/auth";
import { getFirestore, FieldValue } from "firebase-admin/firestore";
import {
  onCall,
  HttpsError,
  type FunctionsErrorCode,
} from "firebase-functions/v2/https";
import {
  parseRequestedRole,
  canonicalRoleLabel,
  validateVerificationDecision,
  validateAccountStatusChange,
  isOwnerUid,
  ValidationError,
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
