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
