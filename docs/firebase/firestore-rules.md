# FoodLink — Firestore Security Rules (Phase 4)

Source of truth: `firestore.rules` in the repo root. Deploy (owner
only, after review):

```powershell
firebase deploy --only firestore:rules
```

Never edit the rules in the console without copying the change
back here.

## What the rules enforce

- **Deny by default.** Every collection not listed in the file
  (donations, pickup requests, allocations, …) is closed until its
  phase writes rules for it with tests.
- **`users/{uid}`**: the owner reads their own document; an admin
  reads any. Create: the owner only, client-owned fields only
  (`displayName`, `phone`, `email`, `donorType`), and the email
  must match the authenticated user's email. Update: the owner
  only, client-owned fields only. No client can write `role`,
  `accountStatus` or `emailVerified` — there is no rule that
  allows those keys. Delete: never.
- **`ngoProfiles/{uid}`**: the owner NGO and admins read; the
  owning NGO creates/updates client-owned organisation fields
  only. No client can write `verificationStatus`. Delete: never.
- **`ngoVerifications/{id}`**: the owning NGO and admins read; no
  client writes at all (server-only).
- **`auditLogs/{id}`**: admins read; no client writes at all.
- **Admin checks** read the mirrored custom claim
  (`request.auth.token.role == "Admin"`, DEC-10). Until the
  Functions that mirror the claim are deployed, no user carries
  it and the admin branches are closed — fail closed.

## How the rules are tested

True enforcement testing needs the Firebase Emulator Suite with
`@firebase/rules-unit-testing` (see the checklist below). That
cannot run in the Linux VM used for this phase (no Firebase CLI,
no Java), so no emulator run is claimed here. What exists instead:

- `test/firestore_rules_test.dart` — static invariants over the
  rules file itself: deny-by-default catch-all present, no
  permissive `allow write: if true`, the trusted field names never
  appear in a client-writable position, the owner/admin checks are
  present. It guards against an accidental permissive edit; it
  does **not** prove the rules engine enforces them.
- The client-side guards are tested for real: the repository
  tests prove the app never sends a trusted field in a client
  write (`test/firestore_profile_repository_test.dart`) and that
  `updateUser` refuses role/status/verification changes
  (`test/auth_repository_test.dart`,
  `test/firebase_auth_repository_test.dart`).

## Emulator checklist (owner, Windows)

Prerequisites: Firebase CLI + Java installed; the repo at the
Phase 4 commit.

```powershell
# From the repo root. Starts the Firestore emulator with the
# repo's rules; no real project is touched.
firebase emulators:start --only firestore
```

With the emulator running, run the rules tests (to be added with
the emulator setup — the static test above is the placeholder
until then). At minimum, prove each of these against the emulator
before the rules are deployed:

1. Unauthenticated read of `users/{uid}` → denied.
2. A signed-in user reads their own `users/{uid}` → allowed;
   another user's → denied.
3. A signed-in user creates their own `users/{uid}` with only
   client fields → allowed; with a `role` key → denied.
4. A signed-in user updates their own `displayName` → allowed;
   updates `accountStatus` → denied.
5. An Admin (custom claim `role: "Admin"`) reads another user's
   document → allowed.
6. Any client write to `ngoVerifications/{id}` or `auditLogs/{id}`
   → denied.
7. Any read/write on an unlisted collection (e.g.
   `donations/{id}`) → denied.
