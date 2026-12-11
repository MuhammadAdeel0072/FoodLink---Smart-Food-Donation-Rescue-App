# FoodLink Cloud Functions (Phase 4)

Trusted server logic for FoodLink: the **only** writers of the
trusted fields (`users/{uid}.role`, `accountStatus`,
`emailVerified`, `ngoProfiles/{uid}.verificationStatus`). Clients
can never write those fields — `firestore.rules` denies it and the
app has no API for it.

## Functions

| Function | Type | Who can call | What it does |
|---|---|---|---|
| `completeRegistration` | callable | the signed-in user, for themselves | Claims Donor/NGO at registration: creates `users/{uid}` (+ `ngoProfiles/{uid}` for NGOs) with the server-set role and mirrors it into custom claims. Refuses Admin and any second role. |
| `reviewNGOVerification` | callable | Admin (claim or role document) | Decides an NGO verification (pending → verified/rejected, verified → suspended, suspended → verified), writes the decision record + audit entry. |
| `setAccountStatus` | callable | Admin | Suspends/reactivates an account: same guards as the app (reason required, no self-suspension, never the only active admin). Suspension disables the Auth user and revokes refresh tokens. |
| `provisionAdmin` | callable | project owner only | Creates or promotes an administrator account. |

The pure rules (role parsing, transition table, status guards,
owner check) live in `src/validation.ts` — dependency-free, unit
tested with `npm test`. The handler wiring in `src/index.ts`
(callable plumbing, Admin SDK calls, transactions) is reviewed by
reading and exercised end-to-end after deployment (below).

## Status: source only — NOT deployed

Deploying needs **Blaze billing** (DEC-05) and the owner's
explicit approval. Do not deploy from this machine without it.

## Before deploying (owner)

1. **Confirm DEC-09** (Functions language/runtime/region — still
   pending). This scaffold uses TypeScript, Node 20 and the default
   region (us-central1). If the owner picks otherwise, change
   `package.json` (`engines`), `tsconfig.json` and the deploy
   command; the rules in `src/validation.ts` do not change.
2. **Decide the environment** (DEC-05): which Firebase project
   this deploys to — `foodlink-donor-app-2026` is the project
   configured in the repo; confirm whether it serves as Dev or Prod
   when the second environment is created.
3. **Set the owner secret** for `provisionAdmin` (never commit it):
   ```powershell
   firebase functions:secrets:set OWNER_UID
   # paste the owner's Firebase Auth UID when prompted
   ```
   Find the UID in the Firebase console (Authentication → Users →
   the owner's account → User UID). Until it is set,
   `provisionAdmin` refuses every call.
4. **Enable Blaze** on the target project (console → Upgrade),
   only with the owner's explicit approval.

## Deploy (owner, after the steps above)

```powershell
cd functions
npm install
npm test        # unit tests for the trusted rules (no live project needed)
npm run build   # tsc — must be clean
firebase deploy --only functions
```

Also deploy the rules the Functions rely on (from the repo root):

```powershell
firebase deploy --only firestore:rules
```

## Verify after deploy (owner, Windows)

1. Register a Donor in the app → the app calls
   `completeRegistration` → check in the console that
   `users/{uid}` has `role: Donor` and the custom claim is set
   (Authentication → user → Custom claims).
2. Register an NGO → `ngoProfiles/{uid}` exists with
   `verificationStatus: notSubmitted`.
3. Sign in as the provisioned Admin → approve the NGO in the app
   (or call `reviewNGOVerification`) → `ngoProfiles/{uid}` shows
   `verified`.
4. Suspend the NGO (`setAccountStatus`) → the NGO's next sign-in
   fails with "This account is suspended." and its Auth user shows
   Disabled in the console.
5. Call `completeRegistration` a second time for the same account
   → `already-exists`. Call it with `role: "admin"` →
   `invalid-argument`. Call `provisionAdmin` as a non-owner →
   `permission-denied`.

## Local testing

- `npm test` — the rule unit tests (no emulator, no credentials).
- Emulator (needs the Firebase CLI + Java on the machine):
  ```powershell
  firebase emulators:start --only functions,firestore,auth
  ```
  The handler wiring can then be exercised against the emulators;
  the VM used for this phase has neither the CLI nor Java, so no
  emulator run is claimed here.

## Files

- `src/index.ts` — the four handlers.
- `src/validation.ts` — the pure, tested rules.
- `test/validation.test.ts` — the rule tests (`node:test`).
- `package.json` — `firebase-functions ^7.4.0`,
  `firebase-admin ^14.6.0`, TypeScript, Node 20 engines.
