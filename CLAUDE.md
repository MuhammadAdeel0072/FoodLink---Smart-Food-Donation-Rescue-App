# CLAUDE.md — FoodLink

FoodLink is a Flutter (Android-first) **Smart Food Donation & Rescue** app connecting
**Donors**, verified **NGOs** and **Administrators**, with a limited **Guest** view.
It is an academic project (Riphah International University, BSSE 5-2, MAD course) that
should still reach a credible local-pilot quality bar.

## 0. Source of truth — read before you implement

- **SRS Version 2.0 is the authoritative requirements baseline:**
  `docs/requirements/FoodLink_SRS_Version_2.0.docx` (supersedes SRS v1.0).
- Before implementing, changing or reviewing any feature:
  1. Find the relevant requirement IDs (FR-xx, NFR-xx, BR-xx, TC-xx) in
     `docs/requirements/traceability-matrix.md`, and read the SRS section it cites.
  2. Check `docs/requirements/decision-register.md`. If the feature depends on a
     decision marked **PENDING USER DECISION**, stop and ask. Do not guess an answer.
  3. Read the relevant docs under `docs/architecture/`, `docs/firebase/`, `docs/testing/`.
  4. Load the matching project skill (`.claude/skills/*`). `foodlink-srs` comes first for
     any feature work.
- **Read the SRS from the verified Markdown copy**
  `docs/requirements/FoodLink_SRS_Version_2.0.md`. It is a verbatim conversion, checked
  word for word against the .docx on 2026-12-10. If the two ever differ, the .docx wins.
  Never edit or regenerate the .docx, and never edit the .md by hand. Regenerate it
  from the .docx instead (see `.claude/skills/foodlink-srs/SKILL.md`).
- Never invent requirements. If the SRS is silent, say so and ask.
- Cite **SRS v2.0 IDs** in new code comments, tests and docs. Existing code comments
  cite **v1.0 IDs** (for example "FR-22" for one approved request, "FR-19" for
  eligibility). These mean something else in v2.0. See the mapping in
  `docs/requirements/traceability-matrix.md` §5. Correct them only in files you are
  already changing, or in a dedicated task.

## 1. Current implementation state (audited 2026-12-10)

- **Phase 1 local prototype.** Everything runs in memory: no Firebase dependency, no
  persistence, no backend. `pubspec.yaml` depends only on Flutter, `cupertino_icons` and
  `flutter_lints`.
- `lib/state/donor_state.dart` holds `DonorState`, a ~1,260-line `ChangeNotifier`
  singleton (`DonorState.instance`). It holds **all** business rules for Donor, NGO and
  Admin. Tests build their own `DonorState(seed: false, ...)`.
- `lib/repositories/` has **synchronous** abstract contracts with `InMemory*`
  implementations: `DonationRepository`, `PickupRequestRepository`, `LocalAuthRepository`.
  Firebase will need async (`Future`/`Stream`) contracts, and that will ripple through
  state and UI. Plan it as a deliberate migration step.
- Demo accounts with **plain-text passwords** are seeded in
  `lib/repositories/local_auth_repository.dart` and listed in `docs/ADMIN_IMPLEMENTATION.md`.
  They are prototype-only and must be removed when Firebase Auth arrives. Never carry them
  into Firestore, seed scripts or production.
- Status enums do not match SRS v2.0 §6.2/§6.3 yet:
  - `DonationStatus`: `available, requested, reserved, collected, delivered, cancelled, removed`
  - `PickupRequestStatus`: `pending, approved, rejected, cancelled`; collected/delivered
    are derived from the donation (`NgoRequestStage`).
- The prototype has no divisibility, allocations, food-safety fields, photos, NGO
  verification, notifications, complaints, audit log, reschedule/no-show, expiry job,
  distribution records, email verification or password reset.
- `legacy/` is **untracked** old code. `flutter analyze` reports 61 errors, all from
  `legacy/test/*`. `lib/` and `test/` have 0 errors (37 infos). Don't edit, delete or
  commit `legacy/` without approval.
- Baseline: `flutter test` gives **130/130 passing** (Flutter 3.47.5, Dart 3.13.4).
- `README.md` is outdated: it still describes the simplified preview build.
- Full gap analysis: `docs/requirements/traceability-matrix.md`.

## 2. Technology stack (SRS §8.1)

| Layer | Technology |
|---|---|
| Client | Flutter + Dart, Android-first (other platform folders exist but are not targets) |
| Identity | Firebase Authentication (email/password, email verification, password reset) |
| Data | Cloud Firestore |
| Files | Firebase Cloud Storage (donation photos, **private** NGO verification documents) |
| Trusted logic | Cloud Functions for Firebase (callable + Firestore triggers + scheduled) |
| Push | Firebase Cloud Messaging (best-effort) |
| Client attestation | Firebase App Check |
| Local dev/test | Firebase Emulator Suite (Auth, Firestore, Storage, Functions) |
| VCS | Git + GitHub (`origin` = MuhammadAdeel0072/FoodLink---Smart-Food-Donation-Rescue-App) |

No separate SQL database, no Node/Express REST backend, no service-account credentials in
the Flutter app (SRS §8.3, §12).

## 3. Architecture (SRS §8.2), with target code layout

```
Flutter presentation (screens/widgets)  -> loading/empty/offline/error/success states
        | (state: ChangeNotifier today; DEC-08 for future choice)
State / controllers  ->  Repositories (interfaces)  ->  Firebase data sources
        |                                              |-- Firestore (permitted reads/writes)
        |                                              |-- Storage (uploads via rules)
        |                                              '-- Cloud Functions (trusted ops)
Trusted business layer (Cloud Functions): role/ownership checks, allocation transactions,
status transitions, audit/history, notifications, scheduled expiry
Security layer: Firestore Rules, Storage Rules, App Check, least-privilege IAM
```

- UI must not hold business rules. Validation runs on the client (UX) **and** in Cloud
  Functions (security). Client validation is never a security boundary.
- Sensitive operations go **only** through trusted server code: approving or rejecting
  requests, allocating quantity, confirming collection or distribution, changing roles,
  verifying NGOs, moderation, resolving disputes, and every status transition.
- See `docs/architecture/architecture-overview.md`.

## 4. Roles and permissions (SRS §3, §3.1)

| Role | May | May NOT |
|---|---|---|
| Guest | Welcome/about, general food-safety guidance, register/login | See donation details, addresses, contacts; perform actions (FR-72) |
| Donor | Manage own profile and donations; view requests on own donations; approve/reject; coordinate pickup; cancel with reason; view history | Touch other donors' data; set statuses directly |
| NGO | Manage own org profile; submit verification; browse eligible donations; request quantities (**only when Verified + active**); coordinate pickup; record collection and distribution; report issues | See exact address/contacts before approval; self-verify |
| Admin | Review NGO verification; suspend/reactivate accounts; moderate listings; resolve complaints; view metrics and audit | Be self-assigned; act unlogged |

Non-negotiables: role and verification state are **server-controlled** (custom claims
and/or server-written `users/{uid}`). Clients must never self-assign Admin or Verified
NGO (FR-04, TC-02). Suspended, disabled or unverified accounts are blocked from restricted
actions on the backend (FR-08).

## 5. Core workflows (SRS §6)

**Donor:** register → verify email → profile → create donation (food info, quantity, unit,
divisible flag, safe-use deadline, pickup window, general area, photos, declaration) →
review requests (NGO verification badge, qty, proposed time) → approve/reject (reason) →
confirm pickup window and private instructions → see collection, distribution and history.

**NGO:** register → org profile → submit verification (private docs) → wait for admin
decision → browse eligible donations (earliest deadline first; filter by category,
deadline, area, quantity, availability) → request qty + proposed time → after approval see
private pickup details → reschedule/cancel with reason → record collection (actual qty,
optional pickup code, rejection-at-collection reason) → record distribution (distributed,
remaining, exception reason, aggregate beneficiary count) → history.

**Admin:** secure sign-in → verification queue (approve/reject/suspend with reason;
reviewer and timestamp recorded) → user management (suspend/reactivate with reason) →
listing moderation (hide/remove with reason) → complaints/disputes → monitoring, audit
log, impact summary.

**Request statuses (§6.2):** Pending → Approved → Scheduled → Collected → Delivered →
(closed). Also Rejected, Cancelled, Expired, No-show, Disputed.
**Donation statuses (§6.3):** Draft, Available, Partially Reserved, Reserved, Partially
Collected, Collected, Completed, Expired, Cancelled, Under Review.
Donation and request statuses are **separate**, and only trusted backend code changes
them. The client never writes an arbitrary status.

## 6. Business rules — always enforce (SRS §4.2, summarised)

BR-01 positive quantity + unit + future pickup window + deadline after listing time ·
BR-02 unavailable donations never appear in search · BR-03 deadline ranking ≠ safety
certification · BR-04 only active verified NGOs request · BR-05 0 < requested ≤ available ·
BR-06/07 divisible may have multiple approvals within quantity; non-divisible max one ·
**BR-08 reservation/approval/quantity updates are atomic and server-enforced** · BR-09 no
quantity hold while Pending (MVP default) · BR-10 approved ⇒ scheduled window + recorded
final outcome · BR-11 no Delivered before Collected · BR-12 collected/distributed in
[0, approved] unless audited admin correction · BR-13 cancellation needs reason +
notification · BR-14 automatic expiry · BR-15 exact address/contacts only for authorized
parties · **BR-16 immutable audit/history for every sensitive transition and admin action**
· BR-17 reviews only after completed transaction · BR-18 aggregate beneficiary counts only.

## 7. Functional / non-functional requirements

72 FRs (FR-01…FR-72) in 11 groups and 15 NFRs (NFR-01…NFR-15), each with a priority
(Must/Should/Could), are tracked with status in
**`docs/requirements/traceability-matrix.md`**. Group map:
§5.1 Auth FR-01–09 · §5.2 Donor FR-10–19 · §5.3 NGO verification FR-20–25 ·
§5.4 Discovery/requests FR-26–33 · §5.5 Allocation/status FR-34–41 ·
§5.6 Pickup/exceptions FR-42–49 · §5.7 Distribution/impact FR-50–54 ·
§5.8 Notifications FR-55–59 · §5.9 Complaints/moderation FR-60–63 ·
§5.10 Admin FR-64–69 · §5.11 Guest FR-70–72. Acceptance tests TC-01…TC-24 are in SRS §14.
Scope control (§15.1): never trade away server-side authorization or quantity integrity
to save time.

## 8. Firebase architecture and data model (SRS §8.3, §9, §10)

Logical collections (names may change, access boundaries may not): `users`, `ngoProfiles`,
`ngoVerifications` (private), `donations` (public listing fields only), private pickup
details (restricted doc via `privateAddressRef`), `donationImages`, `pickupRequests`,
`allocations` (server-only), `pickupEvents` (append-only), `distributionRecords`,
`notifications` (server-created; recipient may update `readAt` only), `deviceTokens`,
`complaints`, `reviews`, `auditLogs` (append-only, admin-read, server-created).

Cloud Functions (behaviour is normative, names are not): `createDonation`,
`submitPickupRequest`, `decidePickupRequest`, `reschedulePickup`, `cancelRequest`,
`confirmCollection`, `recordDistribution`, `expireDonations` (scheduled),
`submitNGOVerification`, `reviewNGOVerification`, `createNotification`, `moderateComplaint`.

Rules: Firestore and Storage rules **deny by default**. Use server timestamps and
server-generated IDs for critical records. Use transactions for allocation + request
state + audit. In-app notification docs are the durable record; FCM is best-effort and
its failure must never roll back a transaction (FR-58). Never put private address, phone
or document data in notification text (FR-59). Use separate dev and prod projects if
deployed beyond a demo. Details: `docs/firebase/firebase-implementation-plan.md`.

## 9. Security and privacy (SRS §13, NFR-02/03/04/10)

- Every protected operation is authorized **on the backend**. Hiding a button is not
  authorization.
- Inside every trusted function, re-check auth, role, account status, ownership and the
  current record state.
- Verification documents stay in private Storage paths. Never use public download URLs
  for them.
- Exact pickup address and phone are revealed only after approval, and only to that
  donor and NGO.
- Validate file content-type and size in Storage rules. Don't trust extensions.
- Use idempotency keys or duplicate checks for submit operations (TC-21). Rate-limit
  sensitive callables where feasible. Use App Check.
- Collect minimal personal data. Store no beneficiary identities.
- Plan: `docs/firebase/security-strategy.md`.

### Secrets — hard rules
- Never read, print, log, paste or commit `.env*`, service-account JSON, private keys,
  keystores (`*.jks`, `*.keystore`), `key.properties` or API tokens.
  `.claude/settings.json` denies reading the common ones.
- Never put admin SDK credentials or privileged keys in the Flutter app.
- `google-services.json` / `firebase_options.dart` commit policy is pending (DEC-13). Ask
  before committing them.

## 10. UI/UX preservation rules

- The current visual system is **"Warm Rescue"**: `lib/core/theme/donor_theme.dart`
  (`DonorColors`, `DonorSpace`, `DonorRadius`, `DonorShadows`, `DonorTheme`). It is used
  across Donor, NGO and Admin screens (commit 27837b5). Primary green is
  `DonorColors.primary` `0xFF176B45`, and the canvas is `0xFFF8F8F2`.
  `lib/app.dart` still seeds a legacy `ThemeData` (`0xFF16845B`). `lib/core/theme/app_colors.dart`
  is a constants file that is not wired into the theme.
- Navigation is `lib/widgets/role_nav_shell.dart`. Donor has Home, My Donations, a raised
  green **create** button, Pickup Requests and Profile. NGO has Home, Browse, My Requests,
  History and Profile. Admin has Dashboard, Users, Donations, Requests and More.
- Reuse the existing components: `widgets/donor/donor_components.dart` (cards, chips,
  `DeadlineRing`, `FoodSafetyNote`, `DonorEmptyState`, `showDonorSnack`, …),
  `widgets/donor/donor_cards.dart`, `widgets/ngo/ngo_widgets.dart`, `status_chip.dart`,
  `confirm_dialog.dart`, `empty_state.dart`, `admin_stat_card.dart`.
- **Don't redesign, restyle or re-layout existing screens** unless the task requires it
  or the user approves. New screens must look like they belong.
- SRS §11.1: green primary action, explicit status labels (never colour alone),
  loading/empty/offline/success/error states, confirm destructive actions, keep form
  input after recoverable failures, ask for permissions just in time, never show exact
  address or private phone on public cards. Always show the "FoodLink does not certify
  food as safe" notice (FR-71, BR-03).
- Accessibility (NFR-11): touch targets ≥ 48 dp, AA contrast, scalable text, semantic labels.

## 11. Flutter coding standards

- Follow `analysis_options.yaml` (`flutter_lints`). New or changed code must add **no
  new** analyzer warnings or errors in `lib/` or `test/`.
- Keep layers apart (NFR-08): screens/widgets → state → repository interface →
  data source. No Firebase calls from widgets.
- Model `toMap`/`fromMap` must never include secrets or passwords. Use Firestore
  `Timestamp` and numeric quantities with explicit units.
- Only show success after the backend confirms (FR-41). Surface errors clearly, and don't
  leak whether an account exists (FR-09).
- Centralise new user-facing strings so Urdu can be added later (NFR-12).
- Paginate lists that come from Firestore (NFR-05).
- Don't add a dependency without saying why, and don't change state-management
  approach without approval (DEC-08).
- Format with `dart format`, and only on files you changed.

## 12. Testing requirements

- Before reporting any code task done, run `flutter analyze --no-pub lib test` and
  `flutter test --no-pub`, and report the real output. Use `--no-pub` so
  `pubspec.lock` isn't silently rewritten.
- Business-rule changes need unit tests. UI changes need widget tests.
- Firebase work needs emulator tests, and **rules unit tests for every role/ownership
  case** (NFR-02, TC-02, TC-06, TC-17, TC-18).
- Allocation work needs concurrency tests (TC-09, TC-10).
- Keep the existing 130 tests green. If a test must change, explain why. Never weaken
  an assertion just to make it pass.
- Strategy: `docs/testing/testing-strategy.md`. Skill: `foodlink-testing`.

## 13. Git and GitHub workflow

- Development target branch: `main`. Note that GitHub `origin/HEAD` points to
  `iqtedar` (see DEC-16).
- At the start of every task, run `git status`, `git branch --show-current` and
  `git log --oneline -5`.
- Preserve unrelated local changes. At setup time those were the modified
  `pubspec.lock` and the untracked `legacy/`.
- **Never** without explicit approval: commit, push, `reset --hard`, `clean`,
  `checkout -- <path>`, `restore`, `stash`, `rebase`, `branch -D`, or amending
  published commits. **Never force-push.** Never overwrite remote changes.
- Before asking to commit: show `git status` and the full `git diff --staged`, list
  exactly which files go in, and stage files **by name**. Never use `git add -A` or
  `git add .`.
- Never commit generated or IDE files, `build/`, secrets, or unrelated files.
- Skill: `github-workflow`.

## 14. Development phases

See `docs/development/roadmap.md`. P0 Claude setup (done) → P1 requirement
reconciliation and decisions → P2 Firebase foundation (Auth, users, rules, emulators) →
P3 donation domain on Firestore + Storage → P4 trusted workflows (Functions, allocation,
audit) → P5 pickup coordination, outcomes, expiry → P6 notifications → P7 admin
verification, moderation, complaints → P8 hardening, docs, release.

## 15. Unresolved decisions

All are in `docs/requirements/decision-register.md` and marked **PENDING USER
DECISION**. That covers SRS Appendix B (DEC-01…DEC-07) plus implementation decisions
found in the audit (DEC-08…DEC-19). Don't implement anything that depends on one
until the user decides.

## 16. Firebase safety

- Never run `firebase deploy`, `firebase use`, project creation, data deletion, or any
  command that touches a **real** Firebase project without explicit approval.
  Use the Emulator Suite for development and tests.
- Never connect tests to production.

## 17. Definition of done

Requirement IDs identified → decisions checked → implementation follows the layers →
analyzer clean (no new issues) → tests written and passing (output shown) →
traceability matrix updated → `git status`/`git diff` reviewed → changes summarised →
**wait for user approval before committing**.

## 18. Claude Code assets in this repo

- Skills (`.claude/skills/`): `foodlink-srs`, `flutter-development`, `foodlink-ui-ux`,
  `firebase-architecture`, `firebase-security`, `foodlink-testing`, `github-workflow`.
- Agents (`.claude/agents/`): `flutter-architect`, `firebase-engineer`,
  `security-reviewer`, `ui-ux-reviewer`, `test-engineer`, `code-reviewer`.
- Settings: `.claude/settings.json` (team permissions). Personal overrides go in
  `.claude/settings.local.json`, which is git-ignored.
