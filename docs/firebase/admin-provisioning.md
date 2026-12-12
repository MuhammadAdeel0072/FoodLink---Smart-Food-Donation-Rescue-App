# FoodLink — Admin Provisioning (Spark demo, DEC-06)

Decision: **only the project owner provisions Admin accounts. No
in-app Admin creation, ever.** Under the 2026-12-12 Spark scope
decision this is done by hand in the Firebase Console — no Cloud
Functions, no Admin SDK script, no custom claims, no billing.

## Why

Admin is the highest-privilege role: admins review NGO
verifications, suspend accounts, moderate listings and read the
audit log. If any client path could create an Admin, the whole role
system would only be as strong as the weakest client. So
`firestore.rules` allows client registration with role **Donor or
NGO only** and makes `role` immutable; the only way an Admin
document comes to exist is the owner writing it in the Console,
which bypasses security rules. Authorisation is document-based: a
signed-in user is an Admin exactly when their `users/{uid}`
document says `role: 'Admin'` and `accountStatus: 'active'` — so
suspending or demoting an Admin in the Console takes effect
immediately, with no token/claims lag.

## Procedure (exact)

Do this in the demo project **`foodlink-donor-app-2026`** (repeat in
`foodlink-donor-app-dev-2026` only if a dev Admin is needed; UIDs
differ per project).

1. **Create the Auth account first.** Either register in the app as
   a Donor with the Admin's email/password, or Firebase Console →
   Authentication → Users → Add user. Note the account's **User
   UID** (Console → Authentication → Users).
2. **Open the profile document.** Console → Firestore Database →
   `users` collection → document with ID = that UID.
   - If the account registered in the app, the document already
     exists with role `Donor` (or `NGO`): edit it in place.
   - If the Auth user was created in the Console, no document
     exists yet: add a document with **Document ID = the UID**
     (do not use auto-ID) and add every field below.
3. **Set exactly these fields** (types matter — strings unless
   noted):

   | Field | Type | Value |
   |---|---|---|
   | `displayName` | string | The Admin's name, e.g. `FoodLink Admin` |
   | `phone` | string | Contact phone, or `''` if none |
   | `email` | string | The Auth account's email, exactly as registered |
   | `donorType` | string | `''` (empty — donor types are for Donors only) |
   | `role` | string | `Admin` |
   | `accountStatus` | string | `active` |
   | `createdAt` | timestamp | When the account was created (keep the existing value if editing) |
   | `updatedAt` | timestamp | Now |

   No other fields. In particular there is no `emailVerified` or
   `verificationStatus` field on `users` — email verification comes
   from the Auth token, and Admins have no NGO profile.
4. **Verify the Admin's email address — mandatory, no exemption.**
   The verification gate applies to Admin exactly as to Donor/NGO:
   an unverified Admin sees only the "Verify your email address"
   screen in the app, and `firestore.rules` denies every admin
   branch (`isAdmin()` requires `email_verified == true` in the
   Auth token) until the address is verified. There is deliberately
   no silent Admin exemption. Either:
   - the Admin opens the verification link sent to their inbox
     (registering in the app as a Donor in step 1 sends one; the
     verification screen's "Resend verification email" sends
     another), then taps "I've verified — check again"; or
   - the owner marks the address verified in the Console:
     Authentication → Users → the Admin account → mark email as
     verified (Console action; the app cannot do this).
   Until one of these is done the Admin is locked out of the
   dashboard and of all admin operations — that lockout is the
   intended behaviour, not a provisioning error.
5. **Sign in** in the app with that account. The Admin dashboard
   opens (once step 4 is done). If sign-in fails closed ("couldn't find your account
   profile" / suspended), re-check: document ID is the UID, `role`
   is exactly `Admin` (case-sensitive), `accountStatus` is exactly
   `active`, `email` matches the Auth email, timestamps are
   timestamp-typed (not strings).

## Rules that keep this safe

- **Never client-create an Admin.** Registration rules reject
  `role: 'Admin'`; role is immutable for clients, so a Donor/NGO
  cannot promote themselves, and an Admin cannot promote anyone
  from the app either. Promotion/demotion is Console-only, by the
  owner.
- The in-app Admin `addUser` path does not create a usable account
  by itself: the new account stays **pending** (cannot sign in)
  until a valid `users/{uid}` document exists — via the user
  registering themselves, or via this Console procedure for an
  Admin.
- An Admin can suspend/reactivate **other** accounts from the app
  (`accountStatus` only, under rules, audited in append-only
  `auditLogs`); an Admin cannot suspend themselves. To suspend or
  demote an Admin, the owner edits the document in the Console
  (`accountStatus: 'suspended'`, or change `role`).
- Admin remains monitoring/moderation only for pickup requests:
  never submits, approves or rejects a request, never marks
  Collected/Delivered, never changes request ownership or workflow.
- Whether NGO approval is any-Admin or a designated approver is
  still undecided (DEC-06 remnant); interim behaviour is any
  signed-in active Admin may review.

## Optional future path (Blaze, not deployed)

`functions/` contains a `provisionAdmin` callable (owner-UID
secret, claims mirroring) from the earlier production-oriented
plan. It is **optional, not deployed, and not required** for the
academic demo; deploying it would need a future explicit owner
decision to enable Blaze. See `functions/README.md`.
