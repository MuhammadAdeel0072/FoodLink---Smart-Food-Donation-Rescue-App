---
name: foodlink-testing
description: Plan, write and run FoodLink tests, including Dart unit tests, widget tests, integration tests, Firebase Emulator tests, Firestore/Storage security-rules tests and regression checks mapped to SRS TC-01..TC-24. Use when adding or changing behaviour, fixing a bug, verifying a task before reporting it done, or designing a test plan.
---

# FoodLink testing

Strategy document: `docs/testing/testing-strategy.md`.

## 1. Current suite (baseline 2026-12-10: 130 passing)

| File | Covers |
|---|---|
| `test/donor_test.dart` | DonorState donor rules (create, edit, cancel, approve, reject) |
| `test/donor_ui_test.dart` | Donor screens |
| `test/ngo_test.dart` | NGO rules and screens |
| `test/ngo_admin_test.dart` | NGO + admin dashboards |
| `test/admin_test.dart` | Admin rules and screens |
| `test/validators_test.dart` | `lib/core/utils/validators.dart` |
| `test/widget_test.dart` | App boot, navigation shell, layout fit |

Pattern: create an isolated `DonorState(seed: false, ...)` with in-memory repos, or use
seed data where the tests already do. Pass `state:` into screens. Never use
`DonorState.instance` in tests.

`legacy/test/*` is untracked old code that doesn't compile. It isn't part of the suite.
Don't "fix" it without approval.

## 2. Commands

```sh
flutter test --no-pub                          # whole suite
flutter test --no-pub test/donor_test.dart     # one file
flutter test --no-pub --plain-name "approve"   # by name
flutter analyze --no-pub lib test              # analyzer (ignore legacy/)
# Firebase phases (once configured):
firebase emulators:exec --project demo-foodlink "npm --prefix functions test"
firebase emulators:exec --project demo-foodlink "npm --prefix tests/rules test"
flutter test integration_test/ -d <android-emulator-id>
```
`--no-pub` stops `pubspec.lock` from being rewritten as a side effect.

## 3. What to write for each kind of change

| Change | Required tests |
|---|---|
| Business rule (state/function) | Unit tests: happy path + each rejection reason + boundary (0, negative, = available, > available, past/future dates) |
| Screen/widget | Widget test: renders, loading/empty/error state, key action, confirmation dialog for destructive actions |
| Model | `toMap`/`fromMap` round-trip; server-only fields absent from client write payload |
| Firestore/Storage rules | Rules tests for allow **and** deny per role, owner, status (see `firebase-security` §7) |
| Cloud Function | Unit (validation, transition table) + emulator integration; concurrency for allocation |
| Bug fix | Regression test that fails before the fix |

## 4. SRS acceptance mapping

Name tests or add comments with the TC ID so the traceability matrix can link them:
TC-01 register roles · TC-02 self-assign denied · TC-03 unverified NGO blocked ·
TC-04/05 listing valid/invalid · TC-06 private address hidden · TC-07 valid request ·
TC-08 non-divisible approve · TC-09 concurrent approvals · TC-10 over-quantity ·
TC-11 cancel approved · TC-12 no-show/expiry · TC-13 Delivered before Collected ·
TC-14 over-collect · TC-15 distribution · TC-16 FCM failure · TC-17 cross-user edit ·
TC-18 bad upload · TC-19 verification reject · TC-20 moderation audit · TC-21 network
drop/idempotency · TC-22 logout · TC-23 deadline expiry · TC-24 review on incomplete.

Concurrency (TC-09): run N parallel `decidePickupRequest` calls against the emulator
and assert `sum(reserved) <= totalQuantity` and that exactly the expected number
succeed.

## 5. Regression workflow (before reporting any task done)

1. `flutter analyze --no-pub lib test`: no new issues compared with the baseline
   (0 errors; 37 infos as of 2026-12-10).
2. `flutter test --no-pub`: everything passes. Paste the final summary line.
3. Run emulator and rules suites if Firebase code or rules changed.
4. If a test fails: investigate and fix the code. Change a test only if it is wrong, and
   say so explicitly. **Never** delete or loosen assertions to get green.
5. Report the exact commands and results. If you couldn't run something, say so.

## 6. Manual / device checks (NFR-05, NFR-07, NFR-11)

Record device, OS version, network conditions and results in
`docs/testing/testing-strategy.md` §Evidence when doing an Android emulator or physical
device pass.
