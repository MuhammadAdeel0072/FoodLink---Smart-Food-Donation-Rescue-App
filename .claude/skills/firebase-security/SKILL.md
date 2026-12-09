---
name: firebase-security
description: FoodLink security and privacy, covering Firestore and Storage security rules, role-based authorization, custom claims, private pickup and verification data, trusted server operations, secrets handling and security testing. Use whenever writing or reviewing rules, auth or role logic, Cloud Functions authorization, file uploads, notifications content, or anything touching personal or private data.
---

# Firebase security for FoodLink

Strategy document: `docs/firebase/security-strategy.md`. SRS references: §3.1, §8.3, §13,
NFR-02, NFR-03, NFR-04, NFR-09, NFR-10, NFR-14, BR-15, BR-16, TC-02, TC-06, TC-17, TC-18.

## 1. Threat model (what must never happen)

1. A user gives themselves Admin or makes their NGO Verified (FR-04, TC-02).
2. An unverified or suspended NGO creates a pickup request (BR-04, TC-03).
3. A donation is over-allocated through concurrent approvals (BR-08, TC-09).
4. Someone other than the approved donor and NGO, or an admin, reads an exact pickup
   address or phone (BR-15, TC-06).
5. Verification documents are reachable by anyone except the owning NGO and admins.
6. A client writes a status, quantity, audit record or notification directly.
7. Audit or history records are edited or deleted (BR-16).
8. Private data appears in push or notification text (FR-59).
9. Secrets end up in the app or the repo.

## 2. Authorization model

- Role truth: **custom claims** (`role`, optionally `ngoVerified`) set only by Admin SDK
  code, mirrored in a server-written `users/{uid}.role`. Which one is primary is DEC-10.
  Until the user decides, design rules that check the server-written doc. Clients can't
  write it either way.
- Admin provisioning goes only through a trusted owner process (DEC-06). There is no
  in-app path to become an admin.
- Every callable re-checks auth, role, `accountStatus == 'active'`, email verification
  where required, ownership, and the current state **inside the transaction**.

## 3. Firestore rules — conventions

```
rules_version = '2';
service cloud.firestore {
  match /databases/{db}/documents {
    // default: deny everything not matched below
    function signedIn() { return request.auth != null; }
    function uid() { return request.auth.uid; }
    function me() { return get(/databases/$(db)/documents/users/$(uid())).data; }
    function isAdmin() { return signedIn() && me().role == 'admin' && me().accountStatus == 'active'; }
    function onlyChanges(keys) { return request.resource.data.diff(resource.data).affectedKeys().hasOnly(keys); }
    ...
  }
}
```

Field ownership guide (enforce with `onlyChanges` / `keys().hasOnly`):
| Collection | Client may | Server only |
|---|---|---|
| users/{uid} | owner: read own; update `displayName`, `phone` | `role`, `accountStatus`, `emailVerified`, create |
| ngoProfiles/{uid} | owner: profile text fields | `verificationStatus` |
| ngoVerifications | owner and admin: read | all writes via function |
| donations | verified active NGO: read eligible public fields; owner: read own | create/update via functions (or tightly-validated owner create, if DEC allows); `status` and quantities always server |
| private pickup details | approved NGO for that donation + owner donor + admin: read | all writes |
| pickupRequests | participants + admin: read | all writes |
| allocations, pickupEvents, auditLogs | (auditLogs: admin read) | all writes; never update/delete |
| notifications | recipient: read; update **only** `readAt` | create |
| deviceTokens | owner: create/update/delete own | — |
| complaints | reporter: create (validated) and read own; admin read | status/resolution |

Rules are **not filters**. Queries must include the same constraints the rules check
(for example `where('status','in',eligible)`), or reads fail.

## 4. Storage rules

- `donations/{donationId}/{file}`: owner donor writes; `contentType.matches('image/(jpeg|png|webp)')`;
  `size < 5 * 1024 * 1024` (the exact limit is a design choice, so record it); reads for
  signed-in users allowed to see the listing.
- `ngoVerifications/{uid}/{file}`: owner write; read **owner + admin only**;
  allowed types are PDF and images; size limit; never `getDownloadURL` for sharing.
- Don't trust file extensions. Also validate in the function that records the metadata
  (SRS §13.3).

## 5. Privacy rules

- Exact address and phone stay out of `donations`, `notifications`, FCM payloads, logs
  and analytics.
- Store aggregate beneficiary counts only (BR-18). Never collect beneficiary identities.
- Retention and deletion rules are pending decision (NFR-14). Don't build deletion
  flows until they're defined.

## 6. Secrets

- Never read or print `.env*`, service-account JSON, `*.jks`, `*.keystore`,
  `key.properties`, or tokens. `.claude/settings.json` denies the common paths.
- Functions secrets go through `defineSecret` / Secret Manager, never in source.
- If you spot a committed secret: stop, tell the user, and recommend rotation. Don't
  rewrite history yourself.
- Known prototype issue: plain-text demo passwords in
  `lib/repositories/local_auth_repository.dart` and `docs/ADMIN_IMPLEMENTATION.md`.
  These must not survive the Firebase Auth migration.

## 7. Security testing (required for every rules or function change)

Use `@firebase/rules-unit-testing` against the emulator. For each collection, test:
unauthenticated, wrong role, wrong owner, suspended account, unverified NGO, correct
actor, attempt to write server-only fields, attempt to update or delete append-only
docs. Map the tests to TC-02, TC-03, TC-06, TC-17 and TC-18. Functions tests cover
forbidden transitions (TC-13, TC-14) and concurrency (TC-09).

## 8. Review checklist

- [ ] Default deny is intact. No `allow read, write: if true` / `if request.auth != null` blanket rules.
- [ ] No client path can write role, verification, status, quantity, audit or notification.
- [ ] Every new field has an owner (client or server) and a rule enforcing it.
- [ ] Private data isn't duplicated into public docs, notifications or logs.
- [ ] Storage type and size are validated, and private paths are unreadable by others.
- [ ] Every function checks auth, role, status, ownership and state inside the transaction.
- [ ] Tests cover allow **and** deny cases.
