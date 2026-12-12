# FoodLink — Decision Register

Decisions that must be made **by the project team** before the dependent work starts.
Claude must not invent answers. Every open item stays **PENDING USER DECISION** until the
user records a decision here (with date and who decided).

- **DEC-01…DEC-07** come verbatim from SRS v2.0 **Appendix B — Decisions to Confirm
  Before Implementation**.
- **DEC-08…DEC-19** were found during the Claude Code setup audit (2026-12-10). They are
  implementation decisions the SRS doesn't settle. Options are listed for context only.
  None of them is a recommendation that has been adopted.

| ID | Decision | Source | Blocks | Status |
|---|---|---|---|---|
| DEC-01 | Exact pilot city/area; whether the team has real donor/NGO testers | SRS App. B; §2.4, §4.1 | Seed data, area filters (FR-27), usability tests (NFR-01) | **PENDING USER DECISION** |
| DEC-02 | Food categories for the pilot and the category-specific required fields | SRS App. B; FR-12, §4.1 | Donation model/form (FR-10, FR-12), filters | **PENDING USER DECISION** |
| DEC-03 | Implement one-time pickup-code confirmation in the academic release, or leave it as a Should | SRS App. B; FR-44 | `confirmCollection` design | **DECIDED 2026-12-10** (see Decision log) |
| DEC-04 | Reservation policy for pending requests (MVP default per BR-09 is *no hold*), and exact expiry/cancellation cutoffs | SRS App. B; BR-09, BR-14, FR-45, FR-48, §6.4 | Allocation functions, `expireDonations` | **DECIDED 2026-12-10** (see Decision log) |
| DEC-05 | Firebase environments and billing plan | SRS App. B; §8.3, NFR-13 | Any real Firebase project, deployment | **DECIDED 2026-12-11; UPDATED 2026-12-12** — demo `foodlink-donor-app-2026` + dev `foodlink-donor-app-dev-2026`, both Spark, **no Blaze** (see Decision log) |
| DEC-06 | Administrator account provisioning process and who may approve NGOs | SRS App. B; §13.1 | Admin claims, `reviewNGOVerification` | **DECIDED 2026-12-11** (see Decision log) |
| DEC-07 | Local food-handling guidance and legal obligations for the pilot | SRS App. B; §2.3 | Safety copy (FR-71), declaration text (FR-12) | **PENDING USER DECISION** |
| DEC-08 | Flutter state management going forward: keep `ChangeNotifier`/`DonorState`, split into per-feature notifiers, or adopt a package (Provider, Riverpod, Bloc…) | Audit; NFR-08 | Async/Firebase migration | **DECIDED 2026-12-11** (see Decision log) |
| DEC-09 | Cloud Functions language, Node runtime version and region | Audit; §8.1 | `functions/` scaffold | **DECIDED 2026-12-12** — TypeScript + Node 22 + asia-south1; **UPDATED 2026-12-12: Functions optional, not deployed, not required for the Spark demo** (see Decision log) |
| DEC-10 | Role source of truth | Audit; FR-04, §13.1 | Security rules | **DECIDED 2026-12-11; UPDATED 2026-12-12** — document-based roles only (`users/{uid}.role`), **no custom claims for the demo** (see Decision log) |
| DEC-11 | What to do with the untracked `legacy/` folder (keep untracked, exclude from analyzer, move outside the repo, delete, or commit). It currently causes 61 `flutter analyze` errors | Audit | Clean analyzer baseline | **PENDING USER DECISION** |
| DEC-12 | Migration of status enums to SRS §6.2/§6.3 (handling of `requested`, `delivered`, `removed`; whether Draft is used; stored vs computed Expired) | Audit; FR-38 | Data model, all workflow code and tests | **DECIDED 2026-12-10** (see Decision log) |
| DEC-13 | Commit policy for Firebase client config (`android/app/google-services.json`, `lib/firebase_options.dart`) | Audit; §18 "without committing secrets" | `flutterfire configure` | **DECIDED 2026-12-11** (see Decision log) |
| DEC-14 | The existing uncommitted `pubspec.lock` change (removes transitive `listen`, changes `test_api` 0.7.14 → 0.7.12): keep and commit separately, or leave | Audit (pre-existing user change) | Clean commits | **PENDING USER DECISION** |
| DEC-15 | Data retention/deletion rules for inactive accounts, reports, verification files and transaction history | NFR-14, §13.2 | Account deletion flows, Storage lifecycle | **PENDING USER DECISION** |
| DEC-16 | Branch strategy: GitHub default branch (`origin/HEAD` → `iqtedar`) vs development target `main`; PR base branch; branch protection on `main` | Audit | PRs, CI | **PENDING USER DECISION** |
| DEC-17 | Theme consolidation: legacy `ThemeData` in `lib/app.dart` (`0xFF16845B`) and `lib/core/theme/app_colors.dart` vs the Warm Rescue `DonorTheme` (`0xFF176B45`) | Audit; §11.1 | Any global theming change | **PENDING USER DECISION** |
| DEC-18 | Handling of prototype demo accounts and seed data after the Firebase migration (for example emulator-only fictional seed, labelled demo accounts in a dev project) | Audit; §2.4, §18 | Seed scripts, auth migration | **DECIDED 2026-12-11** (see Decision log) |
| DEC-19 | Allowed upload content types and maximum sizes for donation photos and verification documents; max photos per donation | Audit; FR-13, FR-21, §13.3 | Storage rules, upload UI | **DECIDED 2026-12-10** (see Decision log) |
| DEC-20 | Where Donor notifications live: bell with unread badge in the Donor dashboard app bar (current interim, no new tab) vs a bottom-bar destination | Donor implementation (2026-12-10); FR-57 | `donor_dashboard_screen.dart`, `role_nav_shell.dart` | **PENDING USER DECISION** |
| DEC-21 | Guest scope beyond SRS §3: whether guests may see anonymised listing summaries (category, general area, deadline) or aggregate impact figures. The current Guest area shows neither and reads no shared data | All-roles implementation (2026-12-10); §3, FR-70 – FR-72 | `guest/guest_home_screen.dart`, future Firestore rules | **PENDING USER DECISION** |

## Interim implementation while decisions are pending (2026-12-10)

These are reversible prototype choices, not decisions. Each one is replaced
once the matching decision is recorded.

- **DEC-07:** the declaration text is interim (`DonorStrings.declarationText`).
- **DEC-02:** the existing 8 categories; food details are free text with no
  category-specific rules.
- **DEC-21:** the Guest area follows SRS §3 literally (welcome/about, how it
  works, safety guidance, register/sign in).
- **Phase C validation rules (reversible, SRS is silent on the details):**
  names 2–80 characters; donor phone optional but validated, NGO phone
  required; passwords at least 6 (donor) / 8 (NGO, admin) characters with a
  letter and a number and no leading or trailing space; the duplicate-email
  message does not describe the existing account (FR-09).
  (Password rule decided 2026-12-11 — see Decision log, 'Password policy'.)
- **Complaints vs disputes (DEC-12 implementation, Phase C):** every report
  keeps its own Submitted → In review → Resolved / Dismissed lifecycle. Only
  a "Pickup or transaction issue" about an Approved / Scheduled / Collected
  / No-show pickup also disputes it (`opensDispute`), as SRS §6.2 defines
  Disputed; the form warns before sending. Only that report can cancel the
  pickup.
- **NGO profile edits (Phase C):** editing never changes verification. When a
  pending or verified NGO changes its name, official email or address,
  administrators are notified so they can re-check; the status is not reset
  automatically.

### Superseded interim choices (replaced in Phase B, 2026-12-10)

Kept for history. None of these is current behaviour any more:

- DEC-12: enums unchanged, derived "Partially reserved/collected",
  "Scheduled", "Expired" stored as Cancelled, the `underReview` flag and
  the derived "Disputed". Replaced by the stored §6.2/§6.3 statuses (see
  the DEC-12 log entry).
- DEC-04: approved reservations kept after the deadline; no cut-off.
  Replaced by auto-close at the deadline and the cut-off at the scheduled
  pickup time.
- DEC-03: no pickup code. Replaced by the code plus the donor fallback.
- DEC-19: `photoRefs` only, no picker; verification document *names* typed
  by hand. Replaced by real pickers with content/size validation.

- **DEC-06:** any signed-in administrator may review NGO verifications and
  create further admin accounts in this prototype. Public registration can
  never create an Administrator. Real provisioning (custom claims, who may
  approve NGOs) waits on DEC-06 and DEC-10.
  Superseded 2026-12-11 by DEC-06 Option B: only the project owner provisions
  Admin accounts; no in-app Admin creation.

- **DEC-18 (Phase C, user-directed):** the login form has no demo shortcut or
  credential list. The seeded accounts are flagged `isSampleAccount` and are
  reached only through the separate "Demo preview (sample data)" entry on the
  welcome screen, which signs in to a sample account only, refuses a
  suspended one, and shows a "Demo preview · sample data" banner. Sample NGOs
  stay "Verified (demo)". Their plain-text passwords still exist in memory
  (normal login and tests use them). What happens to sample data in the
  Firebase phase is still **PENDING** under DEC-18.
  Superseded 2026-12-11 by DEC-18 Option A (see Decision log). Production
  one-tap demo bypass must be removed (Auth Phase 5); demo accounts exist only
  in the Auth emulator; a dev-only demo preview may remain for instructor
  demonstrations.

## Decision log

Record each decision when it is made:

```
### DEC-xx — <title>
- Decision:
- Decided by / date:
- Rationale:
- Affected requirements / docs updated:
```

### DEC-19 — Upload content types, sizes and photo count
- Decision: Donation photos: JPEG or PNG, at most 5 MB each, at most 5 per
  donation. NGO verification documents: PDF, JPEG or PNG, at most 10 MB each,
  at most 5 per submission. Use the `image_picker` (photos) and `file_picker`
  (documents) packages. In this prototype the selected files are kept locally
  (device path plus validated metadata); no Firebase Storage is introduced.
- Decided by / date: project owner (Muhammad Adeel), 2026-12-10, Phase B.
- Rationale: FR-13 and FR-21 require real files with type and size validation;
  the SRS does not name the limits.
- Affected requirements / docs updated: FR-13, FR-21, FR-29, FR-65, §13.3;
  traceability matrix, testing strategy. Storage rules must enforce the same
  limits when Firebase arrives (§12).

### DEC-03 — Pickup-code confirmation
- Decision: Implement a one-time 6-digit pickup code. The donor sees it once
  the pickup is scheduled; the NGO enters it to confirm collection. Fallback:
  the donor confirms the handover in the app, with a recorded reason, when the
  code cannot be used. Duplicate confirmations are refused.
- Decided by / date: project owner, 2026-12-10, Phase B.
- Rationale: FR-44 (Should) plus its fallback clause; FR-43 collection record.
- Affected requirements / docs updated: FR-43, FR-44, FR-49, TC-13.

### DEC-04 — Reservation, cancellation cut-off and expiry
- Decision: Pending requests hold no quantity (BR-09). An approved pickup may
  be cancelled by the donor or the NGO, with a mandatory reason, until the
  scheduled pickup time; after that it must be completed, reported (no-show)
  or expire. When the safe-use deadline passes, pending requests expire and
  approved-but-uncollected allocations are closed automatically as Expired
  with a recorded reason; their reserved quantity is released, donor, NGO
  and administrators are notified, and all history/audit is kept.
- Decided by / date: project owner, 2026-12-10, Phase B.
- Rationale: BR-14, FR-45, FR-48, §6.4.
- Affected requirements / docs updated: FR-45, FR-48, BR-09, BR-13, BR-14.

### DEC-12 — Status model migration
- Decision: Adopt the complete SRS v2.0 models as **stored** statuses: request
  status (§6.2: Pending, Approved, Scheduled, Collected, Delivered, Rejected,
  Cancelled, Expired, No-show, Disputed) and donation status (§6.3: Draft,
  Available, Partially Reserved, Reserved, Partially Collected, Collected,
  Completed, Expired, Cancelled, Under Review), kept separate. Prototype values
  are migrated (`requested` → Available, `delivered` → Completed, `removed` →
  Cancelled by an administrator, `underReview` flag → Under Review, expired
  markers → Expired). Every change goes through a transition table and is
  written to history with actor, time, previous/new status and reason.
- Decided by / date: project owner, 2026-12-10, Phase B.
- Rationale: FR-38, FR-39, §6.2, §6.3.
- Affected requirements / docs updated: FR-38, FR-39, FR-53, §6.4 disputes.

### DEC-10 — Role source of truth
- Decision: Option C — Firestore `users/{uid}.role` is the source of truth,
  mirrored into Firebase custom claims by trusted logic (Cloud Function /
  Admin SDK). Clients never write `role`; rules and Functions read the
  document, and claims carry the mirrored value for fast checks.
- Decided by / date: project owner (Muhammad Adeel), 2026-12-11, Phase 0.
- Rationale: the document is the durable, auditable record and the single
  place a role change is made; claims mirror it so rules and client routing
  can check role without a document read. Follows the Auth plan §3.2
  recommendation. FR-04, §13.1.
- Affected requirements / docs updated: FR-04, FR-23, FR-66;
  firebase-implementation-plan.md §3 (`users.role` server-only) and §4
  (`reviewNGOVerification`, `setAccountStatus`); Phase 4 implementation
  (`firestore.rules`, registration function).

### DEC-06 — Administrator provisioning
- Decision: Option B — only the project owner provisions Admin accounts. No
  in-app Admin creation. (In-app `createAdminAccount` is removed in the Auth
  implementation, Phase 5.)
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: Admin is the highest-privilege role; provisioning stays with the
  owner so no client path can create an Admin (closes the client-settable-role
  escalation path for Admin). Auth plan §8 #2.
- Affected requirements / docs updated: FR-04, FR-66, FR-67; Phase 4/5
  implementation. Open: whether NGO approval is any-Admin or a designated
  approver — not decided here; the current interim (any signed-in Admin may
  review) continues until decided.

### DEC-18 — Demo accounts and seed data
- Decision: Option A — demo accounts exist only in the Firebase Auth emulator.
  The production one-tap demo bypass must be removed. A dev-only demo preview
  may remain if needed for instructor demonstrations, backed by emulator
  accounts only.
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: seeded accounts with known passwords must never exist in a real
  project; the emulator gives the same demo/test convenience without the
  credential exposure. Auth plan §8 #3 and #11.
- Affected requirements / docs updated: FR-02, FR-05; Phase 1 (local repo
  demoted to test fake) and Phase 5 (seed/bypass removal);
  `docs/ADMIN_IMPLEMENTATION.md` seed references to be removed in Phase 5.

### DEC-05 — Firebase environments and billing gate
- Decision: Separate development and production Firebase environments. Do not
  enable Blaze billing or deploy Cloud Functions without explicit owner
  approval.
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: dev/prod separation keeps test data and real pilot data apart and
  keeps cost and deployment under the owner's control; Blaze unlocks Functions
  and scheduled jobs, so it needs its own approval. SRS App. B; §8.3, NFR-13.
- Affected requirements / docs updated: firebase-implementation-plan.md §1
  (env table) and §2; Phase 4 registration function is blocked until Blaze is
  approved (owner-run Admin-SDK script is the fallback). Open: backup approach
  and deployment owner — not decided here; those two points stay open under
  DEC-05.

### DEC-08 — State management
- Decision: Keep the `DonorState` singleton with an asynchronous
  `AuthRepository`. No new state-management package.
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: the singleton already holds all workflow state; making only the
  auth boundary async is the smallest change that unblocks the Firebase
  migration. Auth plan §8 #5; NFR-08.
- Affected requirements / docs updated: Phase 1 implementation
  (`auth_repository.dart` contract, `DonorState.auth` type change).

### DEC-13 — Firebase client config commit policy
- Decision: Keep `firebase_options.dart` and `google-services.json` committed
  in the repo.
- Decided by / date: project owner, 2026-12-11, Phase 0 (decided-by-fact: both
  files were committed in 86bd693 "Configure Firebase for FoodLink").
- Rationale: FlutterFire-generated client config is needed to build and run
  the app; it contains no server secrets. SRS §18 "without committing secrets"
  is satisfied because these files hold client identifiers, not private keys.
- Affected requirements / docs updated: firebase-implementation-plan.md §2
  step 4.

### Email verification gating
- Decision: Require a verified email for NGO pickup requests. Email
  verification is separate from NGO verification — one does not imply the
  other, and the two are checked independently.
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: a pickup request is the first trust-bearing action an NGO takes;
  requiring a verified email there is the narrowest gate that satisfies SRS
  §13.1 "where appropriate" without blocking registration, browsing, or
  profile completion. Keeping the two verifications separate avoids conflating
  an email check with the Admin's vetting of the organisation.
- Affected requirements / docs updated: FR-03, FR-24, FR-30; Auth plan Phase 3
  (verification gating in guards).

### Password policy
- Decision: Keep Donor minimum 6 and NGO minimum 8 characters, with at least
  one letter and one number. (Admin minimum 8 with the same letter-and-number
  rule, as in the Phase C validation rules.)
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: keeps the existing app-side rule and its tests; Firebase's own
  minimum is 6, so the Donor rule matches the platform and the NGO rule is
  stricter by design. Auth plan §8 #8.
- Affected requirements / docs updated: FR-01, FR-02; Phase 1 validation
  (unchanged); Firebase console password policy to be set to match (Phase 1
  console checklist).

### Registration path
- Decision: Use trusted Cloud Functions for registration (`onUserCreate` /
  `completeRegistration` creating `users/{uid}` and `ngoProfiles/{uid}` with a
  server-set role), subject to the DEC-05 billing decision.
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: only trusted logic may write role/status/verification fields;
  client-side registration cannot be trusted with them. Blocked until Blaze
  billing is approved; the fallback is an owner-run Admin-SDK script (Auth
  plan §8 #9).
- Affected requirements / docs updated: FR-01, FR-04, FR-24;
  firebase-implementation-plan.md §4; Phase 4 implementation.

### Auth emulator
- Decision: Use the Firebase Auth emulator for development and tests.
- Decided by / date: project owner, 2026-12-11, Phase 0.
- Rationale: dev and tests never touch the real project; demo/test accounts
  live in the emulator only (DEC-18). Auth plan §8 #10, §6 #11.
- Affected requirements / docs updated: Phase 1 test setup (`USE_EMULATORS`
  dart-define wiring); firebase-implementation-plan.md §2 step 5.

### DEC-09 — Cloud Functions language, runtime and region
- Decision: TypeScript, Node 22 (`engines.node: "22"`), region
  **asia-south1**, co-located with Firestore. Verified in the
  Firebase Console 2026-12-12: dev project
  `foodlink-donor-app-dev-2026` Firestore database created in
  asia-south1 (production/locked mode); production project
  `foodlink-donor-app-2026` had no database yet and its database
  is to be created in asia-south1 as well. The single
  `setGlobalOptions` region in `functions/src/index.ts` and the
  client provisioner default region both name asia-south1.
- Recorded / date: 2026-12-12, per the owner's production-release
  brief and the production-readiness audit. Node 22 is forced by
  the locked dependencies (firebase-admin 14.6.0 requires Node
  ≥22; the Node 20 runtime is decommissioned), and TypeScript is
  the existing scaffold language. This entry does **not** decide
  Blaze billing or any release identity — those remain owner
  decisions (DEC-05 billing gate unchanged).
- Rationale: the Node 20 pin was undeployable with the locked
  firebase-admin; region must match where Firestore/Storage
  actually live or every callable fails.
- Affected requirements / docs updated: §8.1;
  `functions/package.json`, `functions/README.md`,
  `docs/firebase/final-report.md`, `docs/firebase/security-audit.md`.

### DEC-05 — Environment project IDs (note)
- Note: the owner has named the environments — production
  `foodlink-donor-app-2026`, development
  `foodlink-donor-app-dev-2026` (emulator `demo-foodlink`).
  `.firebaserc` records aliases `demo`/`dev` with `default` =
  dev, so a bare deploy never targets the demo; deploys should
  still name `--project` explicitly, dev first.
- Recorded / date: 2026-12-12, per the owner's production-release
  brief. This note does not change the DEC-05 decision above:
  Blaze billing and Functions deployment still need explicit
  owner approval, and the backup approach / deployment owner
  points remain open.
- Affected requirements / docs updated: `.firebaserc`,
  `docs/firebase/final-report.md`, `docs/firebase/storage.md`,
  `functions/README.md`.

### Owner scope decision — Spark academic demo (2026-12-12)
- Decision: FoodLink is a **university semester project / academic
  demonstration only**, not a commercial or public production
  service. Firebase stays on the **free Spark plan**: do not upgrade
  to Blaze, add billing, create billable resources, or deploy Cloud
  Functions or any Blaze-requiring service. Features that depended
  on Functions/Storage are redesigned free-plan-compatible while
  keeping secure Donor/NGO/Admin/Guest access and SRS alignment;
  Blaze-gated features are documented with their free alternatives
  (`docs/firebase/final-report.md` §2). Test via the Emulator Suite
  (`demo-foodlink`) and the actual free projects.
- Decided by / date: project owner (Muhammad Adeel), 2026-12-12.
  Supersedes the production-release framing of 2026-12-12 earlier
  that day and every earlier plan that treated Blaze, deployed
  Functions, custom claims or a Storage bucket as required.
- Rationale: a semester demonstration does not justify billing or
  production operations; everything the demo must show works on
  Spark with rules-enforced client writes.
- Affected requirements / docs updated: DEC-05, DEC-09, DEC-10
  (below); `docs/firebase/final-report.md` (status READY FOR
  ACADEMIC DEMO SETUP), `admin-provisioning.md`, `storage.md`,
  `functions/README.md`, root `README.md`; superseded banners on
  `notifications.md`, `firestore-profiles.md`, `security-audit.md`,
  `firebase-implementation-plan.md`, `pickup-requests.md`,
  `firestore-rules.md`, `security-strategy.md`.

### DEC-05 — Update: demo/dev on Spark, no Blaze (2026-12-12)
- Decision: Two free Spark projects — academic demo
  `foodlink-donor-app-2026`, development
  `foodlink-donor-app-dev-2026` — plus the Emulator Suite project
  `demo-foodlink`. **No Blaze on either project**, no billing, no
  billable resources, no Cloud Functions or Storage bucket
  deployment. Deploys are Firestore rules + indexes only, always
  naming `--project` explicitly. (`.firebaserc` aliases `demo`/`dev`
  with `default` = dev; `demo` is `foodlink-donor-app-2026`.)
  The earlier "separate dev/prod, Blaze needs approval" decision is
  superseded: there is no prod, and Blaze is not pending approval —
  it is out of scope unless the owner reverses the scope decision.
  Backup/PITR are unavailable on Spark and accepted as such for
  disposable demo data.
- Decided by / date: project owner, 2026-12-12 (scope decision
  above).
- Affected requirements / docs updated: §8.3, NFR-13;
  `docs/firebase/final-report.md` §2/§4.

### DEC-09 — Update: Functions optional, not deployed (2026-12-12)
- Decision: The TypeScript + Node 22 + asia-south1 choices stand
  for the `functions/` source, but **Cloud Functions are optional,
  not deployed, and not required** for the academic demo. Nothing
  in the demo may depend on a deployed function: registration,
  Admin provisioning, NGO verification/suspension, expiry, photos
  and notifications are client-side under Firestore rules. The
  source is kept as a documented future Blaze path
  (`functions/README.md`); deploying it needs a future explicit
  owner decision reversing the Spark scope.
- Decided by / date: project owner, 2026-12-12 (scope decision
  above). This also supersedes the "Registration path" entry above
  (trusted Functions registration): registration is now a
  rules-validated client write of `users/{uid}` (Donor/NGO only,
  never Admin, role immutable, `accountStatus: 'active'`).
- Affected requirements / docs updated: §8.1, FR-01, FR-04, FR-24;
  `functions/README.md`, `docs/firebase/final-report.md` §1–§3.

### DEC-10 — Update: document-based roles, no claims (2026-12-12)
- Decision: `users/{uid}.role` remains the single source of truth,
  and for the demo it is the **only** mechanism — **no custom
  claims** are written or read. Donor/NGO role documents are
  created by the registering client under rules (never Admin, role
  immutable); Admin documents are written manually by the owner in
  the Firebase Console (`docs/firebase/admin-provisioning.md`).
  Rules read the `users`/`ngoProfiles` documents directly, so
  suspension/demotion/verification changes take effect immediately
  with no claims-refresh lag. The earlier "mirrored into custom
  claims by trusted logic" half of DEC-10 is superseded for the
  demo; claims mirroring remains only in the optional Functions
  path.
- Decided by / date: project owner, 2026-12-12 (scope decision
  above).
- Affected requirements / docs updated: FR-04, FR-23, FR-66;
  `docs/firebase/final-report.md` §1, `admin-provisioning.md`,
  `firestore-profiles.md` (banner).
