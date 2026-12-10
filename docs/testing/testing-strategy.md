# FoodLink — Testing Strategy

SRS §14 (TC-01…TC-24, release acceptance), NFR-02…NFR-11. Working guide:
`.claude/skills/foodlink-testing/SKILL.md`.

## 1. Baseline (2026-12-10, `main` @ 0d8d280, Flutter 3.47.5 / Dart 3.13.4)

| Check | Result |
|---|---|
| `flutter test --no-pub` | **130 passed**, 0 failed |
| `flutter analyze --no-pub lib test` | 0 errors, 0 warnings, 37 infos (30 `prefer_initializing_formals`, 7 `deprecated_member_use`) |
| `flutter analyze --no-pub` (whole repo) | 99 issues: the extra 61 errors + 1 warning all come from untracked `legacy/` (DEC-11) |

After the all-roles prototype work (2026-12-10, uncommitted on `main`): **249 passed**,
0 failed; analyzer still 0 errors, 0 warnings, 37 infos (all pre-existing). New suites:
`ngo_workflow_test.dart`, `admin_workflow_test.dart`, `guest_admin_ui_test.dart`
(role boundaries for Guest/Donor/NGO/Admin, verification, moderation, issues, audit,
reports, privacy, cross-role workflow, layout at 320/360 px with 1.3× text).

Phase A bug fixes (2026-12-10, uncommitted on `main`): **280 passed**, 0 failed; analyzer
unchanged (37 pre-existing infos). `test/phase_a_test.dart` covers reschedule decline and
`confirmPickup` with an open proposal (FR-33/47), unrecorded vs recorded-zero collected
quantities incl. the "Not recorded" display on Delivered listings with no pickup request
(FR-34/43, widget tests), admin account/profile auditing by stable actor ID (FR-68),
history transition details (FR-39) and verification name search (FR-64). Known prototype
limitation: account IDs use `millisecondsSinceEpoch`, so two registrations in the same
millisecond collide; tests that register two accounts wait between them.

Phase B (2026-12-10, uncommitted on `main`): **314 passed**, 0 failed; analyzer unchanged
(37 pre-existing infos, none in Phase B code). `test/phase_b_test.dart` (34 tests) covers:
attachment validation by content sniffing, size and count, and `pickAttachments` with
`FakeAttachmentPicker` (cancel, refused files, limits, permission errors) (FR-13, FR-21,
DEC-19); photo form/details widgets with an injected `LocalPhoto.loader` (no file system);
verification documents without files refused, rejection + resubmission, privacy, NGO
picker flow and admin document view (FR-21/23/25, NFR-03); the pickup code (issued once,
kept out of notifications/history/maps, wrong attempts, lock, donor fallback, duplicate
and unauthorized collection, refusal) (FR-43/44/49, DEC-03); the cancellation cut-off,
deadline auto-close, disputes left alone, and expiry on app start and resume (FR-45/48,
DEC-04); and the stored status model (legacy migration, transition tables, divisible
lifecycle, drafts, disputes, hide/restore) (FR-38/39/61, DEC-12). Shared fixtures:
`test/support/attachments.dart`, `test/support/handover.dart`. Existing tests were
re-pointed to DEC-12 states (for example `reserved` → `partiallyCollected` after a
partial collection, SRS §6.3) and collect with the pickup code; no assertion was weakened.
The donor form's default pickup window now moves forward after 19:00 so
`widget_test.dart` no longer fails in the evening.

Phase C (2026-12-10, uncommitted on `main`): **350 passed**, 0 failed, in two consecutive
full runs; analyzer unchanged (37 pre-existing infos). `test/phase_c_test.dart` (36 tests)
covers: donor issue reporting: valid submission with ID/reference/reporter/related
records/time, required-field validation, donation and pickup ownership, duplicate resend
(TC-21), privacy of other users' reports, status and resolution updates with internal
notes hidden, complaint vs dispute (FR-60/61); widget flows from donation details through
confirmation, My reports and details, validation messages that keep input, the dispute
warning, and the admin cancel-pickup action. Profiles: donor update with audit and no phone
in history, invalid input with the field named, protected fields, signed-out / other-role
/ other-account cases, NGO verification kept and admin alert on identity changes, edit
screens with errors beside fields, discard prompt and cancel (FR-06, FR-20, FR-04).
Registration: valid donor and NGO, every invalid field, duplicate email without account
details, no account on failure, unique IDs, sign-up widget errors beside fields with input
kept (FR-01, FR-09). Demo preview: per-role sample sessions, no account changed, role and
suspension checks kept, sample NGOs only "Verified (demo)", labelled screens and admin
labels, login form without shortcuts. Smaller gaps: admin-account validation and IDs,
"disputed" shown only for real disputes. `widget_test.dart`'s role tests now reach the
dashboards through the Demo preview (the "View Demo" button they used was removed on
purpose); the login test now asserts that no demo shortcut or credentials are shown. The
registration ID collision noted under Phase A is fixed.

Regression rule: no change may reduce the passing count or add analyzer issues in `lib/`
or `test/`.

## 2. Test levels

| Level | Tooling | Scope | When |
|---|---|---|---|
| Unit (Dart) | `flutter_test` | models, validators, state rules, mappers | every logic change |
| Widget | `flutter_test` | screens and components: states, actions, confirmations, accessibility semantics | every UI change |
| Integration | `integration_test` on an Android emulator | end-to-end role journeys against emulators | P3+ |
| Functions unit | Jest/Mocha (DEC-09) | validation, transition tables, quantity math | P4+ |
| Functions emulator | `firebase emulators:exec` | callables/triggers with Firestore emulator; concurrency | P4+ |
| Security rules | `@firebase/rules-unit-testing` | Firestore + Storage allow/deny matrix | P2+ (from the first rule) |
| Manual / device | Android emulator + physical device | NFR-05/07/11, usability (NFR-01) | P8 |

## 3. Acceptance test plan (SRS §14)

| TC | Level(s) | Phase |
|---|---|---|
| TC-01 register roles | integration + function | P2 |
| TC-02 self-assign Admin/Verified denied | rules | P2 |
| TC-03 unverified NGO request rejected | function | P4 |
| TC-04 valid listing visible to eligible NGOs | function + rules + widget | P3 |
| TC-05 invalid listing rejected | unit + function | P3 |
| TC-06 private address hidden | rules | P3 |
| TC-07 valid request + donor notified | function | P4/P6 |
| TC-08 non-divisible approval | function | P4 |
| TC-09 concurrent approvals | function emulator (parallel) | P4 |
| TC-10 over-quantity rejected | function | P4 |
| TC-11 cancel approved | function | P5 |
| TC-12 window passes (expiry/no-show) | scheduled function | P5 |
| TC-13 Delivered before Collected | function | P5 |
| TC-14 over-collect | function | P5 |
| TC-15 distribution outcome | function + widget | P5 |
| TC-16 FCM failure isolation | function (mock FCM failure) | P6 |
| TC-17 cross-user edit | rules + function | P2–P4 |
| TC-18 bad upload | storage rules | P3 |
| TC-19 verification reject | function + rules | P7 |
| TC-20 moderation audited | function | P7 |
| TC-21 network drop / idempotent retry | widget + function | P4/P8 |
| TC-22 logout clears session | widget/integration | P2 |
| TC-23 deadline expiry excluded from search | scheduled function + query | P5 |
| TC-24 review on incomplete transaction | function | P7 (Could) |

## 4. Conventions

- Name tests after behaviour and tag them with SRS IDs, e.g.
  `test('TC-10 rejects request above remaining quantity', ...)`.
- Every bug fix includes a regression test.
- Never weaken an assertion to get green. Explain any test change.
- Seed data is clearly fictional.
- Use `--no-pub` locally so `pubspec.lock` isn't rewritten.

## 5. Evidence log

Record device and manual test evidence here (NFR-05, NFR-07, NFR-11):

| Date | Device / emulator | OS | Network | Scope | Result | Tester |
|---|---|---|---|---|---|---|
| — | — | — | — | — | — | — |
