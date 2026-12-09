---
name: flutter-development
description: FoodLink Flutter architecture and coding practices covering layering, state management, repositories, async and error handling, models and testability. Use when writing or refactoring Dart/Flutter code in lib/, adding models, repositories or state, or migrating the in-memory prototype towards Firebase-backed async code.
---

# Flutter development for FoodLink

## 1. Know the current codebase first

| Area | Location | Notes |
|---|---|---|
| Entry | `lib/main.dart`, `lib/app.dart` | `FoodLinkApp` → `WelcomeScreen` |
| State | `lib/state/donor_state.dart` | One `ChangeNotifier`, `DonorState.instance`; holds Donor, NGO and Admin rules |
| Repos | `lib/repositories/*.dart` | Abstract **sync** contracts + `InMemory*` |
| Models | `lib/models/*.dart` | Immutable, `copyWith`, `toMap`/`fromMap` (millis today) |
| Screens | `lib/screens/{donor,ngo,admin}/`, shared entry screens in `lib/screens/` | Take `DonorState? state` for testability |
| Widgets | `lib/widgets/…` | Role component libraries (see `foodlink-ui-ux`) |
| Utils | `lib/core/utils/` | `validators.dart`, `date_time_utils.dart`, `donor_format.dart` |
| Theme | `lib/core/theme/donor_theme.dart` | Warm Rescue tokens |

Read the files you will touch, and their tests, before editing.

## 2. Layering (NFR-08)

`Screen/Widget` → `State/Controller` → `Repository interface` → `Data source (Firestore / Functions / Storage)`

- Widgets render and dispatch. They never call Firebase and never decide business rules.
- State and controllers hold UI state and orchestrate calls. Client-side checks here are
  only for **UX**. The trusted versions live in Cloud Functions.
- Repositories are the only place that knows about Firestore paths, Functions names and
  serialization.
- Keep `DonorState`'s public API stable when you can. The screens and the 130 tests
  depend on it.

## 3. Migrating to Firebase (async)

The current contracts are synchronous, and Firestore is not. Migrate in steps, never as
a big-bang rewrite:
1. Add async interfaces next to the old ones (for example `Future<DonationModel> create(...)`
   and `Stream<List<DonationModel>> watchByDonor(...)`).
2. Adapt the in-memory implementations to the async interface first, so tests keep
   running offline.
3. Update state methods to `Future<void>`. Expose `isLoading` and `error` per operation.
4. Update screens to await, show progress, disable double-submit, and show success
   **only after** the call resolves (FR-41, TC-21).
5. Add the Firebase implementations behind the same interfaces and inject them in
   `main.dart`.

Don't change the state-management library (Provider, Riverpod, Bloc and so on) without
approval. This is DEC-08 in the decision register.

## 4. Models

- Follow the SRS §9 field names for new Firestore-facing fields: `donorUid`,
  `totalQuantity`, `reservedQuantity`, `safeUseDeadline` and so on. Keep a mapping layer
  if the UI model differs.
- Store Firestore dates as `Timestamp` and quantities as `num` with an explicit `unit`.
- Clients must never write server-computed fields (`status`, `reservedQuantity`,
  `remainingQuantity`, `verificationStatus`, `role`). Keep them out of client `toMap()`
  write payloads, or use separate write DTOs.
- Never serialize passwords, tokens or private documents. Keep private pickup details
  out of public listing models.
- Parse defensively in `fromMap`. Don't silently default critical fields (like
  `status`) to a "happy" value in new code. Surface the parse error instead.

## 5. Errors and async

- Use typed failures (for example `sealed class AppFailure` with `network`,
  `permissionDenied`, `notFound`, `validation(msg)`, `conflict`, `unknown`). Map
  `FirebaseException` and `FirebaseFunctionsException` codes to them in repositories.
- User messages must be clear but must not reveal whether an account exists (FR-09).
- Check `mounted` after every `await` before using `context`.
- Never swallow exceptions. Report the failure to the user, and log without PII.
- Make retries idempotent. Pass a client-generated request key to callables (SRS §13.3).

## 6. Code quality

- `flutter_lints` must stay clean for changed files. Prefer `const`. Keep widgets small.
  Split build methods that are over ~150 lines into private widgets.
- Name things for the domain (`PickupRequest`, `Allocation`), not the UI.
- New strings go in one central place for future Urdu support (NFR-12).
- Comments explain **why** and cite SRS v2.0 IDs.
- No new package without a one-line justification to the user.

## 7. Verify before reporting done

```sh
flutter analyze --no-pub lib test
flutter test --no-pub
```
Paste the summary lines. If anything fails, report it honestly. Don't claim success.
