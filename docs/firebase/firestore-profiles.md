# FoodLink — Firestore Profiles and Trusted Roles (Phase 4)

> **Superseded in part (2026-12-12 Spark scope decision).**
> FoodLink is a university semester project / academic demo on the
> free Spark plan: no Blaze, no Cloud Functions deployment, no
> Storage bucket, no custom claims. Where this document describes
> Blaze/Functions/claims/Storage as required or pending deployment,
> it is historical. Current design and status:
> `final-report.md` (READY FOR ACADEMIC DEMO SETUP).


**Current status (Spark demo): registration writes `users/{uid}`
client-side under rules (role Donor/NGO only, never Admin, role
immutable, `accountStatus: 'active'`); Admin is a Console-written
document; NGO verification/suspension are Admin client writes
under rules with append-only `auditLogs`; email verification comes
from the Auth token (no mirror field). See `final-report.md` §1
and `admin-provisioning.md`. The trusted-Functions design below is
superseded history.**

Historical status: **implemented in code, not deployed.** The client reads and
writes the profile documents below; the security rules
(`firestore.rules`) and the Cloud Functions (`functions/`) exist as
source only. Deploying either needs the owner's explicit approval —
rules via `firebase deploy --only firestore:rules`, Functions via
Blaze billing (DEC-05).

## Collections

### `users/{uid}` — one document per account (SRS §9)

| Field | Owner | Notes |
|---|---|---|
| `displayName` | Client | The user's name. |
| `phone` | Client | Contact phone. |
| `email` | Client (create only) | Must match the Auth user's email (enforced by rules). |
| `donorType` | Client | Phase 3: any bounded string (Donor 1–50 chars — an Admin-configured category from `appConfig/donorTypes` or the donor's "Other" free text; NGO/Admin `''`). See `app-config.md`. |
| `role` | **Trusted only** | `Donor`, `NGO` or `Admin`. The role source of truth (DEC-10 Option C). |
| `accountStatus` | **Trusted only** | `active` / `suspended`. |
| `emailVerified` | **Trusted only** | Mirrored from Firebase Auth by trusted logic; the app reads the flag from the Auth user, never the document. |
| `createdAt`, `updatedAt` | Server timestamps | Set on create/update. |

### `ngoProfiles/{uid}` — one document per NGO organisation (SRS §9)

| Field | Owner | Notes |
|---|---|---|
| `organizationName`, `contactPerson`, `officialEmail`, `phone`, `address`, `serviceArea`, `description`, `workingArea`, `communitiesServed` | Client | Organisation profile fields (the NGO's own edits). |
| `verificationStatus` | **Trusted only** | `notSubmitted` / `pending` / `verified` / `rejected` / `suspended` (FR-22). |
| `createdAt`, `updatedAt` | Server timestamps | |

### `ngoVerifications/{id}` and `auditLogs/{id}` — server-only

Written only by the Functions. `ngoVerifications` holds the
decision records (`ngoUid`, `status`, `reviewerUid`, `reviewedAt`,
`decisionReason`); `auditLogs` holds the append-only trail
(`actorUid`, `actorRole`, `action`, `entityType`, `entityId`,
`timestamp`, `reason`, `metadata`). Clients never write either
collection; the owning NGO and admins may read verification
records, admins only may read the audit log.

## How role resolution works (end to end)

1. **Sign-in** (`FirebaseAuthRepository.login`): Firebase Auth
   checks the credential, then the repository reads
   `users/{uid}` through `ProfileRepository.fetchProfile`
   (`lib/repositories/profile_repository.dart`).
   - Missing or malformed document (unknown role or status) →
     the Firebase session is ended and sign-in fails closed
     ("We couldn't find your account profile…"). No role is ever
     guessed.
   - `accountStatus: suspended` → session ended, "This account is
     suspended."
   - Otherwise the `UserModel` is assembled from the document
     (role, status), the NGO document (verification status,
     organisation fields) and the Auth user (`emailVerified`).
2. **Cold start** (restored session): the auth gate's stream
   resolves the profile from Firestore before routing. A missing
   or malformed document yields a role-less profile, and the gate
   shows its unresolvable-role error screen (session ended). A
   suspended document ends the session and lands on Welcome; the
   next sign-in reports the suspension precisely.
3. **Registration**: the app creates the Auth user, then writes
   the profile documents with **client-owned fields only** — no
   role, no status, no verification. Since the Phase 8 audit the
   session is `provisioningPending` (setup screen, no dashboard —
   the client-asserted role is never trusted); sign-in resolves
   the role from the document. Until trusted provisioning fills
   the role in, sign-in fails closed (see the boundary below).
4. **Profile edits** (`updateProfile`, `updateNgoProfile`,
   `updateUser`): the session record updates immediately and the
   client-owned fields are written to Firestore (best effort).
   Role, status, verification and `emailVerified` can never be
   changed through these methods — `AuthRepository
   .checkUpdateAllowed` throws, and the rules deny the write
   server-side.
5. **Admin / verification workflow** (`suspendUser`,
   `activateUser`, `submitVerification`, `reviewNgoVerification`):
   these call `AuthRepository.updateTrustedFields`, which updates
   the session record only. The durable write belongs to the
   Functions (see below). A change made in-session is remembered
   (`_trustedChangedInSession`) so a re-login in the same session
   does not undo it; once a document read agrees with it, the
   document is authoritative again.

## The provisioning boundary (read this before testing a new account)

A newly registered account has an Auth user and profile documents
**without a role** until trusted provisioning runs. That is
deliberate (DEC-10): no client path may set a role. Until one of
the following happens, the account's next sign-in fails closed:

- **The Functions are deployed** (needs Blaze billing, DEC-05)
  and the app calls `completeRegistration` after sign-up — the
  normal path once deployed. Until then the app does not call it
  (there is no deployed function to call).
- **The owner runs the Admin SDK script** (the fallback in the
  decision register): set `users/{uid}.role` (+ custom claim
  `role`) for the account, and `ngoProfiles/{uid}` for an NGO.

Admin accounts have the same boundary, one step further: only the
owner provisions them (DEC-06) — see `admin-provisioning.md`.
Until provisioned, an admin created in-app cannot sign in.

## What still runs client-side (interim, until the Functions deploy)

- NGO verification submissions and admin verification decisions
  (session record only; the durable write is
  `reviewNGOVerification` / `submitNGOVerification`).
- Account suspension / reactivation (session record only; the
  durable write is `setAccountStatus`, including Auth-user
  disable + token revocation).
- The `users` list the admin screens read is the session's
  accounts, not a Firestore query (admin lists move to the
  `getAdminOverview` Function in a later phase).

None of the above is a security hole in the interim: the rules
deny every client write to the trusted fields, so a tampered
client cannot persist a role, an unsuspension, or a verification
— it can only change its own session record, which the next
sign-in re-reads from the document.

## Verify on Windows (owner)

Prerequisites: the app running against the real project
`foodlink-donor-app-2026`; a Firestore document created by the
owner script or (after deployment) by `completeRegistration`.

```powershell
cd D:\FoodLink\FoodLink---Smart-Food-Donation-Rescue-App
flutter pub get
flutter analyze
flutter test
```

Then in the app: register a Donor → sign out → sign in again
(profile resolves from the document; the dashboard opens).
Delete the `users/{uid}` document in the console → sign in again
→ the gate shows "We couldn't open your account." Change the
document's `role` to a nonsense value → same error screen.
Set `accountStatus` to `suspended` → sign-in reports
"This account is suspended." (Real email delivery for
verification/reset also needs the live project — see the Phase 3
notes.)
