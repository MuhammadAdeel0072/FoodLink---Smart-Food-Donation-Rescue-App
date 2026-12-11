# FoodLink — Admin Provisioning (Phase 4, DEC-06)

Decision: **Option B — only the project owner provisions Admin
accounts. No in-app Admin creation.**

## Why

Admin is the highest-privilege role: admins review NGO
verifications, suspend accounts, and read the audit log. If any
client path could create an Admin, the whole role system would be
only as strong as the weakest client — which is why the decision
register forbids it and the security rules deny every client write
to `users/{uid}.role`.

## The trusted process

### 1. The owner provisions the first (and every) Admin

There are two trusted paths. Both write the same thing — the
`users/{uid}` document with `role: Admin` and the mirrored custom
claim `{role: "Admin"}` — and both are audited.

**A. The `provisionAdmin` Function (preferred, once deployed).**
Needs Blaze billing (DEC-05) and the owner's explicit approval to
deploy; see `functions/README.md`.

1. The owner sets the secret once (never commit it):
   ```powershell
   firebase functions:secrets:set OWNER_UID
   # paste the owner's Firebase Auth UID
   ```
2. The owner calls the function (Firebase console → Functions →
   `provisionAdmin` → Test, or a small Admin SDK script) with:
   ```json
   { "email": "new-admin@example.com", "displayName": "New Admin", "password": "…" }
   ```
   `password` (at least 8 characters) is required only when the
   account does not exist yet. An existing account is promoted
   in place.
3. The function refuses every caller whose UID is not
   `OWNER_UID`, refuses a missing `OWNER_UID` configuration, and
   writes an audit entry (`adminAccountCreated` or
   `adminAccountPromoted`).

**B. Owner-run Admin SDK script (fallback, works today).**
Until the Functions are deployed, the owner runs a one-off script
with the Admin SDK (service-account credentials on the owner's
machine only — never in the repo) that does the same three
writes: `users/{uid}.role = "Admin"`, custom claim
`{role: "Admin"}`, audit entry. The script is not in this repo:
it needs the owner's credentials, so the owner writes (or asks
for) it when the first Admin is needed.

### 2. What the in-app `createAdminAccount` does — and its removal

`DonorState.createAdminAccount` still exists in the app (Phase 4)
and still works against the in-memory session: an admin creates
another admin's Auth user and session profile. But it **cannot
provision a durable Admin**: the Firestore document it writes
carries no role (the rules forbid it), so the new admin cannot
sign in until the owner provisions them through path A or B
above. The method is removed in Phase 5 (DEC-06), when the
trusted path is the only path. Until then it is a convenience for
the demo flow, not a provisioning mechanism — do not mistake a
successful in-app creation for a provisioned Admin.

### 3. NGO approval: still any Admin (open question)

Whether NGO approval is any-Admin or a designated approver is
**not decided** (DEC-06 open remnant). The current interim —
any signed-in Admin may review — continues, in-app and in the
`reviewNGOVerification` Function, until the owner decides.

## Checklist for the owner (first Admin)

1. Create your own Firebase Auth account (register as a Donor in
   the app, or create the user in the console).
2. Provision it as Admin through path A or B above.
3. Sign in with it: the Admin dashboard opens; the role in
   `users/{uid}` reads `Admin` and the custom claim is set.
4. Sign in as that Admin and suspend a test account, then sign in
   as the test account: it reports "This account is suspended."
   (Before the Functions deploy, the suspension is session-only
   in the app — the durable `setAccountStatus` Function is what
   makes it stick across restarts.)
