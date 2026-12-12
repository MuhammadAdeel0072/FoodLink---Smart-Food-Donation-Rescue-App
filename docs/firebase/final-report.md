# FoodLink — Firebase Final Report (Spark academic demo)

Date: 2026-12-12 (scope/status rewrite). Repository:
`MuhammadAdeel0072/FoodLink---Smart-Food-Donation-Rescue-App`, branch
`main`. This report supersedes the Phase 10 report of 2026-12-11 and
its 2026-12-12 production-release update, whose status label was
"BLOCKED BY OWNER APPROVAL OR BILLING". That label no longer applies:
the owner rescoped the project (below) and the implementation was
redesigned so the demo needs no billing at all. Phase history is
summarised in §8; the detailed per-phase record remains in git
history and the phase docs.

## Scope decision (owner, 2026-12-12)

FoodLink is a **university semester project / academic demonstration
only** — not a commercial or public production service. Firebase
stays on the **free Spark plan**:

- **No Blaze upgrade, no billing, no billable resources.**
- **No Cloud Functions deployment.** The `functions/` source is kept
  as an optional future path only (`functions/README.md`).
- Secure Donor/NGO/Admin/Guest access and SRS alignment are kept
  within what Spark allows; every Blaze-gated feature has a free
  alternative (table in §2) or is documented as not included.
- Projects: academic demo `foodlink-donor-app-2026`, development
  `foodlink-donor-app-dev-2026`, Emulator Suite `demo-foodlink`.
  (`.firebaserc` aliases the demo project as `demo` and dev as
  `dev`/`default` — always pass `--project` explicitly.)

Recorded in `docs/requirements/decision-register.md` (owner scope
decision 2026-12-12; DEC-05, DEC-09, DEC-10 updated).

## Final status

**READY FOR ACADEMIC DEMO SETUP**

Meaning: the Spark redesign is implemented in code and rules; what
remains is the owner's one-time demo-project setup in §4 (Console
toggles, one rules+indexes deploy, one manual Admin document) and
the Windows verification in §5. Nothing is blocked by billing, and
no step requires Blaze, Cloud Functions, a Storage bucket, or any
paid resource. Until §4 is done the demo project still runs whatever
rules it already has, so do not demo against it before the deploy.

## 1. How the Spark redesign works

Authorisation is **document-based only** — no custom claims, no
trusted server code:

- **Registration (client, under rules).** The app creates the
  Firebase Auth user, then writes its own `users/{uid}` document
  with exactly the contract fields (`displayName`, `phone`, `email`,
  `donorType`, `role`, `accountStatus`, `createdAt`, `updatedAt`).
  Rules allow `role` **Donor or NGO only — never Admin** — require
  `accountStatus: 'active'`, bind `email` to the Auth token, and
  require server timestamps. A newly registered user can therefore
  sign out and sign back in immediately; there is no provisioning
  wait. **Role is immutable** once present (a legacy role-less shell
  document may be completed by its owner exactly once, Donor/NGO
  only). A missing/malformed role document still fails closed at
  sign-in; no role is ever guessed.
- **Admin (document-based, Console-provisioned).** An Admin is a
  `users/{uid}` document with `role: 'Admin'` and
  `accountStatus: 'active'`, created/edited manually by the owner in
  the Firebase Console, which bypasses security rules. No client
  path can create or promote an Admin. Exact procedure and fields:
  `admin-provisioning.md`. Admin stays monitoring/moderation only
  for pickup requests (never submits/approves/rejects them, never
  marks Collected/Delivered, never changes request ownership).
- **NGO verification and account suspension (Admin client writes,
  under rules).** A signed-in active Admin decides NGO verification
  (`ngoProfiles/{uid}.verificationStatus` only) and suspends/
  reactivates other accounts (`users/{uid}.accountStatus` only,
  never their own, role immutable). Owners may submit/resubmit
  verification (to `pending`) but can never verify, reject or
  suspend themselves. Decisions are recorded in `auditLogs/{id}`,
  which is **Admin append-only** (create + read; never update or
  delete). `ngoVerifications/{id}` remains server-only and unused by
  the app; decisions are audited in `auditLogs` instead.
- **Email verification** is read from the caller's own Auth token
  (`email_verified`); there is no `emailVerified` mirror field on
  `users`. NGO pickup requests still require a verified email,
  separate from NGO verification. (At donor approval the NGO's Auth
  flag cannot be read from the donor's token; the approve rule
  re-checks the `users`/`ngoProfiles` documents — the flag itself
  was proven from the NGO's own token at request creation.)
- **Expiry (client sweep + rules deadline checks).** There is no
  scheduled job. The app sweeps expired donations/requests when it
  runs, and the rules enforce the safe-use deadline on workflow
  writes, so a late action is refused even if no client has swept
  yet. See limitations (§6).
- **Images (base64 in Firestore, no Storage bucket).** Creating a
  Storage bucket requires Blaze on these projects, so donation
  photos live in `donationImages/{donationId}`: fixed slots
  `data1`…`data5` (base64, each ≤ 240,000 chars ≈ 180 KB) with
  `type1`…`type5`, filled contiguously from slot 1, plus `donorUid`,
  `count` and `updatedAt`. The app caps a donation's images at
  900,000 base64 chars in total and the picker compresses to
  1280 px / quality 70 before encoding. Donations reference slots
  as `donationImages/{donationId}/imageN` in `imageRefs`; image
  reads mirror donation reads (owner, Admin, or verified NGO while
  the listing is open or it holds an active pickup lock). Design
  and caps: `storage.md`. `storage.rules` is optional and **not
  deployed** for the demo.
- **Notifications (in-app, realtime).** Workflow events write
  `notifications/{id}` documents, delivered to the app in realtime;
  this is the durable history and works fully on Spark. FCM **push
  sending** needs trusted server code (Functions/Blaze), so it is
  optional and not part of the demo; client token registration
  (`deviceTokens`) remains but nothing sends. See
  `notifications.md`.
- **Rules compiler refactor.** The production Firestore rules
  compiler rejected the earlier ruleset ("too complex to compile")
  although the emulator accepted it. Single-match helpers now live
  inside their match blocks; only **29 database-scope functions**
  remain (limit ≈ 30). The refactored rules deployed successfully
  to the dev project `foodlink-donor-app-dev-2026`. Do not move
  helpers back to database scope without a real deploy check — the
  emulator does not enforce this limit.

Everything else from Phases 4–9 carries over unchanged: donations
and pickup workflow in Firestore with ownership/eligibility/
duplicate-lock/counter rules, `donationPrivate` exact address
(approved NGO only), pickup code in `pickupRequestPrivate`
(donor/Admin only, never the NGO), append-only `pickupEvents`,
deny-by-default rules, deletes denied, Guest = signed-out static
surface reading no shared data.

## 2. What works free vs Blaze-gated

| Capability | Spark demo (free) | Blaze-gated original | Free alternative used |
|---|---|---|---|
| Registration + role | Client writes own `users/{uid}`, Donor/NGO only, role immutable | `completeRegistration` Function + claims mirror | Rules-validated client create; document is the role source of truth |
| Admin accounts | Manual Console document (`role: 'Admin'`) | `provisionAdmin` Function / Admin SDK script | Owner edits the document in the Console (bypasses rules) |
| NGO verification / suspension | Admin client writes under rules + append-only `auditLogs` | `reviewNGOVerification` / `setAccountStatus` Functions | Rules restrict Admin writes to the single status field |
| Email verification | Auth token `email_verified` | `syncEmailVerified` mirror field | Read the token; no mirror to keep in sync |
| Donation photos | Base64 slots in `donationImages/{donationId}` | Firebase Storage bucket + `storage.rules` | Picker compression (1280 px/q70) + per-slot/total caps |
| Notifications | In-app realtime `notifications/{id}` | FCM push via `sendPushForNotification` Function | In-app list/badge; no push sending in the demo |
| Expiry | Client sweep + rules deadline checks | Scheduled `expireDonations` Function | Sweep on app use; rules refuse late workflow writes |
| Pickup workflow | Client batches bound by rules to the causing transition | Callable Functions per transition | Phase 8 rule hardening (per-branch allowlists, exact counter deltas) |
| Custom claims | None — documents only | Mirrored `{role, accountStatus, verificationStatus}` | Rules read `users`/`ngoProfiles` documents directly |
| Backups / PITR | Not available on Spark | Blaze backup/PITR options | Academic demo data only; re-seed by re-registering if lost |

## 3. Optional Blaze path (not required, not deployed)

`functions/` (registration, verification, suspension, Admin
provisioning, pickup callables, scheduled expiry, FCM delivery,
token cleanup) and `storage.rules` are kept in the repo as a
documented future option if the project ever outgrows the academic
demo. Deploying either needs a future explicit owner decision to
enable Blaze; neither is needed for, nor part of, the demo. See
`functions/README.md` and `storage.md`.

## 4. Demo setup checklist (owner, in order)

Project: **`foodlink-donor-app-2026`** (Spark — do not upgrade).

1. **Firebase Console → Authentication → Sign-in method:** enable
   **Email/Password**. (Email verification and password-reset emails
   are sent by Firebase Auth on Spark; no extra setup.)
2. **Firebase Console → Firestore Database → Create database:**
   location **`asia-south1`**, start in **production mode** (locked
   rules; the repo rules replace them in step 3). The location
   cannot be changed later. Skip this step if the database already
   exists — but confirm its location is `asia-south1`.
3. **Deploy Firestore rules + indexes** from the repo root on
   Windows (Firebase CLI signed in as the project owner). Name the
   project explicitly; never rely on the `.firebaserc` default
   (which is dev):

   ```powershell
   cd D:\FoodLink\FoodLink---Smart-Food-Donation-Rescue-App
   firebase deploy --only firestore --project foodlink-donor-app-2026
   ```

   `--only firestore` deploys both `firestore.rules` and
   `firestore.indexes.json` (the single composite index
   `donations(status ASC, safeUseDeadline ASC)`), as wired in
   `firebase.json`. Do **not** deploy `functions` or `storage` —
   both are Blaze-gated and not part of the demo. (Optional sanity
   check first: the same command with
   `--project foodlink-donor-app-dev-2026`; the current rules are
   already deployed and verified compiling on dev.)
4. **Provision the Admin account** by hand in the Console — full
   procedure and exact document fields in
   `admin-provisioning.md`. Short version: register the account in
   the app (or create the Auth user in the Console), then in
   Firestore set its `users/{uid}` document to `role: 'Admin'`,
   `accountStatus: 'active'`, `donorType: ''` with the other
   contract fields. Sign in and confirm the Admin dashboard opens.
5. **Smoke-test the demo** with fresh accounts: register Donor →
   sign out → sign in again (dashboard opens immediately); create a
   donation with a photo; register NGO → verify email → submit
   verification → Admin approves → NGO requests pickup → Donor
   approves → confirm pickup → collect with the code → record
   distribution; check in-app notifications arrive on both sides;
   confirm a second Donor cannot edit the first Donor's donation
   and a guest sees no listings.
6. Never edit rules in the Console without copying the change back
   into `firestore.rules` in the repo.

## 5. Windows verification commands

```powershell
cd D:\FoodLink\FoodLink---Smart-Food-Donation-Rescue-App
git pull
flutter pub get
flutter analyze
flutter test
```

Emulator Suite rules tests (fake project `demo-foodlink` only —
never point them at a real project; needs Node ≥ 20, Java, and the
Firebase CLI):

```powershell
cd tests\rules
npm install
java -version
node --version
firebase --version
firebase emulators:exec --only firestore --project demo-foodlink "npm test"
```

Expected: analyzer 0 errors / 0 warnings (info count may vary with
SDK version); all Flutter tests pass; emulator rules suites pass.
Note the emulator does **not** enforce the production rules-compiler
function limit — the dev deploy in §4 step 3's sanity check is the
proof for that, and it has already succeeded for the current
ruleset.

## 6. Known limitations (accepted for the academic demo)

- **Image caps.** ≤ 5 photos per donation, each ≤ 240,000 base64
  chars (~180 KB), ≤ 900,000 base64 chars total per donation;
  picker compresses to 1280 px / quality 70. Larger/original photos
  are not stored. Base64 inflates size ~33% and counts against
  Firestore document size and Spark read/write quotas — fine for a
  demo, not a production media design.
- **No push sending.** In-app realtime notifications only; FCM
  delivery is Blaze/Functions-gated and not deployed. A closed app
  receives nothing until reopened.
- **Client-driven expiry.** Expired listings are swept when a
  client runs the sweep; with nobody using the app, an expired
  donation can sit un-swept. Rules still refuse workflow writes
  past the safe-use deadline, so nothing can be requested/approved/
  collected late.
- **Admin-created accounts (`addUser`) are pending until their
  document exists.** The in-app Admin "add user" path cannot create
  a usable account by itself: the new account cannot sign in until
  a valid `users/{uid}` document (correct role/status) exists —
  created by the user registering themselves, or by the owner in
  the Console for an Admin. There is deliberately no client path
  that creates an Admin.
- **Async persist rollback.** The app updates its local state
  optimistically and persists to Firestore asynchronously; if the
  persist is refused (rules, network, quota), the local change is
  rolled back / a sync error surfaces and the persisted snapshot is
  reloaded. The Firestore document, not the screen, is the truth.
- **Approval-time email check.** The donor's client/rules cannot
  read the NGO's Auth `email_verified`; approval re-checks the
  profile documents. The flag was proven from the NGO's own token
  when the request was created.
- **Spark quotas.** Daily read/write/delete and storage quotas
  apply; heavy demo traffic can exhaust them until the next day.
  No backups/PITR on Spark — demo data is disposable by design.
- **Email verification gates every role, Admin included.** An
  unverified account (Donor, NGO or Admin) sees only the
  verification screen — no dashboard — and `firestore.rules`
  requires `email_verified == true` for protected operations
  (`hasActiveRole()` / `isVerifiedNgo()`); only setup through
  owner branches (registration, NGO profile create/submit, own
  document reads) works unverified. An Admin provisioned in the
  Console is therefore locked out until their email is verified
  via the inbox link or marked verified in the Console — a manual
  owner step with deliberately no silent exemption (see
  `admin-provisioning.md` step 4).
- **No server-side audit guarantee.** `auditLogs` is Admin
  append-only under rules, but entries are written by the Admin's
  client; a tampered client could omit an entry (it cannot forge
  another actor or edit history). Acceptable for a semester demo;
  the optional Functions path would make audit server-written.
- NGO verification documents and general issue reports without a
  related donation/request remain limited as recorded in the phase
  docs; App Check remains plan-only.

## 7. Rollback

Rules/indexes are the only deployed artefacts, so rollback is a
redeploy of the previous rules:

1. Before deploying a rules change, keep the previous
   `firestore.rules` (it is in git history; note the commit).
2. To roll back, restore that version of `firestore.rules` in the
   working copy and redeploy:
   `firebase deploy --only firestore:rules --project foodlink-donor-app-2026`
   (add `firestore:indexes` only if the index set also changed;
   removing an index is a Console/CLI delete, not a redeploy).
3. Verify with the §4 step 5 smoke test, then commit the rollback
   so repo and deployed rules match again.

Rollback does not undo data already written under the newer rules;
for demo data, delete the affected documents in the Console or
re-seed. There is no billing or Functions state to roll back.

## 8. Phase history (summary)

Phases 0–9 were implemented and pushed to `main` under the earlier
production-oriented plan (decision register; Auth foundation; auth
gate; email verification/reset; Firestore profiles; donations;
pickup requests; Storage images; Phase 8 security audit + fixes;
FCM client + delivery source), and Phase 10 was the integration/
acceptance pass. The 2026-12-12 owner scope decision then rescoped
the project to a Spark academic demo and the implementation was
redesigned as in §1: client registration under rules,
document-based Admin, Admin client writes for
verification/suspension with append-only audit, Auth-token email
verification, client expiry, base64 images, in-app notifications,
and the rules-compiler refactor (29 database-scope functions, dev
deploy verified). Earlier documents that describe Blaze, deployed
Functions, custom claims or a Storage bucket as required are
superseded by this report; where they are kept for history they now
carry a superseded banner.
