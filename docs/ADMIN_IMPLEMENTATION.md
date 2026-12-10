# FoodLink — Admin Module Implementation Report

## Update 2026-12-10 — SRS v2.0 administrator module (on `main`, uncommitted)

Everything below this section is the original report and uses SRS **v1.0** IDs.
This update uses **v2.0** IDs. It is still the in-memory Phase 1 prototype:
no Firebase, no server-side authorization, no persistence.

| Area | SRS v2.0 | Where |
|---|---|---|
| Suspend / reactivate with **mandatory reason**, audited, user notified | FR-07, FR-66 | `DonorState.suspendUser/activateUser(reason:)`, `admin/admin_user_details_screen.dart` |
| NGO verification queue, review (profile, registration details, selected documents, latest decision, history), approve / reject / suspend / reinstate with reason | FR-23, FR-64, FR-65, TC-19 | `state/admin_workflow.dart`, `admin/admin_verification_screens.dart` |
| Listing moderation: hide for review / restore / remove, each with a reason; related reports; audit history | FR-62, FR-67, TC-20 | `hideDonation`, `restoreDonation`, `removeDonation(reason:)`, `admin/admin_donation_details_screen.dart` |
| Transaction oversight: outcome records, no-show, refusal, cancellation reason, derived "Disputed", audit history (private pickup instructions deliberately hidden, BR-15) | FR-64 | `admin/admin_request_details_screen.dart` |
| Issues & complaints: queue with status/category filters and search, details, internal notes, start review, resolve / dismiss with text; reporter notified and sees the outcome | FR-61, FR-67 | `admin/admin_issue_screens.dart` |
| Reports & impact with period filter (7 / 30 days / all): quantities per unit, collections, distributions, people served, expiries, cancellations, participation, issues, disputes | FR-54, FR-69 | `platformReport`, `admin/admin_insight_screens.dart` |
| Audit log: append-only, admin-only read, filters and search | FR-68, BR-16, NFR-10 | `models/audit_log_model.dart`, `AdminAuditLogScreen` |
| Admin notifications: verification submitted, new issue, no-show, refusal at collection; unread badge; mark read; opens the related record | FR-55, FR-57 | `_notifyAdmins`, `AdminNotificationsScreen` |
| Dashboard: Needs attention, Platform tiles, Recent activity | FR-69 | `admin_dashboard.dart` |

Limits that remain: the audit log is in memory and not tamper-proof; admin
provisioning is pending (DEC-06, DEC-10); verification documents are not
uploaded (DEC-19); nothing is enforced by Firestore/Storage rules or Cloud
Functions yet. Tests: `test/admin_workflow_test.dart`,
`test/guest_admin_ui_test.dart`, plus the original `test/admin_test.dart`
(admin action calls now pass a reason, as FR-07/FR-62/FR-66 require).

---


**Branch:** `feature/complete-admin-module` (from `main` @ `4622385`)
**Status:** Implemented in this workspace. **Not verified by execution** — no test
was run (see §6). Nothing on `main` was changed; this branch is for review.

## 1. What was implemented

A complete, functional Administrator module (FR-05, FR-26, FR-27) on the
existing in-memory architecture. No Firebase, no new backend, no second
source of truth, no new dependencies.

- **Real Admin authentication.** Admin login validates credentials against the
  shared auth repository; invalid credentials show a clear error. Only a valid
  Admin account reaches the Admin dashboard. Donor and NGO accounts cannot
  perform Admin actions — every Admin mutation starts with an Admin-role check
  in the state layer, not only in the UI. Secure logout clears the session and
  returns to the welcome screen. No public Admin registration.
- **Admin dashboard** (`lib/screens/admin_dashboard.dart`, extended in place).
  Theme AppBar, welcome card (Admin name, role, profile shortcut, logout),
  **16 statistics computed live from shared data, zero hardcoded numbers**:
  Users (total, donors, NGOs, active, suspended); Donations (total, available,
  requested, reserved, collected, delivered, cancelled, removed); Requests
  (total, pending, approved, rejected, cancelled). No "collected" request
  statistic — the request model has no such status and none was invented.
  Every stat card is tappable to the matching management screen with the
  matching filter applied. Recent donations and recent pickup requests, plus
  management shortcuts. Empty states for every section. No placeholder screens
  remain.
- **User management** (FR-05, FR-26). User list (name, email, phone, role,
  status) with search by name/email, role filter, Active/Suspended filter, and
  clear-filters; user details with derived donation/request counts; Suspend and
  Activate with confirmation dialogs and success/failure feedback. Safeguards:
  cannot suspend your own account, cannot suspend the only Admin account, only
  Active accounts can be suspended, only Suspended accounts can be activated.
  Suspension never deletes the user or touches their donations/requests.
  Suspended accounts cannot log in and cannot perform protected mutations.
- **Donation monitoring and moderation** (FR-26, FR-27). All donations, newest
  first, with search by food/donor name and category/status/deadline filters;
  details with associated pickup requests. Soft removal for Available/Requested
  only: status becomes `DonationStatus.removed` (distinct from Donor
  cancellation), a history event is recorded, pending requests on the donation
  are cancelled consistently, the record is kept and shown as "Removed" in the
  Donor's history. Reserved, Collected and Delivered listings cannot be
  removed; already-Cancelled and already-Removed removals are rejected.
- **Pickup request monitoring** (FR-26). All requests, newest first, with
  search by NGO/food name and request-status / donation-status filters, and
  full details with the related donation. Strictly monitoring-only: Admin
  cannot approve, reject, submit, collect or deliver requests.
- **Admin profile.** Name, email, role, status, phone; edit name/phone with
  validation; secure logout. No password change (no method exists) and no
  password is displayed anywhere.

## 2. Files created (10, including this report)

- `lib/screens/admin/admin_users_screen.dart`
- `lib/screens/admin/admin_user_details_screen.dart`
- `lib/screens/admin/admin_donations_screen.dart`
- `lib/screens/admin/admin_donation_details_screen.dart`
- `lib/screens/admin/admin_requests_screen.dart`
- `lib/screens/admin/admin_request_details_screen.dart`
- `lib/screens/admin/admin_profile_screen.dart`
- `lib/widgets/admin_stat_card.dart`
- `test/admin_test.dart` — 37 tests (30 pure-Dart + 7 widget)
- `docs/ADMIN_IMPLEMENTATION.md` — this report

## 3. Files modified

- `lib/models/user_model.dart` — `AccountStatus {active, suspended}`, `status`
  field defaulting to Active.
- `lib/models/donation_model.dart` — `DonationStatus.removed` + label; a
  Removed donation is automatically ineligible and non-editable.
- `lib/models/donation_history_model.dart` — `donationRemoved` history event.
- `lib/widgets/status_chip.dart` — Removed chip, neutral grey `0xFF6B7280`.
- `lib/core/utils/validators.dart` — added `validatePasswordMin(value, min)`.
- `lib/screens/auth_screen.dart` — signup password validation per role
  (Donor min-6, NGO/Admin min-8).
- `lib/repositories/local_auth_repository.dart` — `updateUser` / `getUserById`,
  suspended-account login gate, role-dependent register minimum.
- `lib/state/donor_state.dart` — Admin getters and `suspendUser` /
  `activateUser` / `removeDonation` / `updateAdminProfile` with Admin-role
  checks; suspension gates on the five donor mutating methods only.
- `lib/screens/admin_dashboard.dart` — rewritten in place to the 16-statistic
  design with the theme AppBar.
- `lib/screens/dashboard_screen.dart` — dispatcher: Admin → Admin dashboard,
  NGO → NGO dashboard, Donor → Donor dashboard.
- `test/donor_test.dart` — two register passwords back to `'secret1'` (valid
  under donor min-6); no assertions changed.
- `test/ngo_admin_test.dart` — one Admin dashboard widget test only, updated
  for the 16-statistic dashboard (`findsWidgets` + a `'Removed'` assertion).
  All NGO tests in the file are untouched.
- `pubspec.lock` — unchanged from `main` (transitive bumps from the Phase 1
  push, already on `main`).

All other files in this branch are identical to `main` @ `4622385`.

### Note: this branch also contains the previously unpushed NGO integration

The shared files above (notably `donor_state.dart`,
`local_auth_repository.dart`, `auth_screen.dart`, `dashboard_screen.dart`)
carry the NGO integration that was already present in the workspace
(`lib/screens/ngo/ngo_dashboard_screen.dart`, NGO state/auth methods,
`test/ngo_admin_test.dart`, restored support files). It is included because
the Admin module shares those files with it and the branch must compile as
one tree; the NGO dashboard file is imported by the dispatcher, so omitting
it would break the build. No Donor or NGO work on `main` was overwritten or
deleted — this is a new branch created from `main`, and `main` is untouched.
The NGO implementation in this branch is the working one from the workspace,
not the old preview.

## 4. Authentication and demo credentials

- Preconfigured Admin account (demo-only, plain text in memory as in Phase 1,
  to be replaced by Firebase Auth in Phase 2):
  - Email: `admin@gmail.com`
  - Password: `Admin@12345`
- Donor demo account: `adeel@foodlink.demo` / `demo1234`
- NGO demo account: `iqtedarNGO@gmail.com` / `Pass1234`
- Passwords are never rendered in user lists or Admin screens (only the
  Create Admin Account dialog has a password field).
- Optional Create Admin Account is retained (Admin-only, min-8 password,
  duplicate-email guard, new admin is not signed in).

## 5. Design

Admin follows the existing FoodLink visual system exactly: primary green
`0xFF16845B`, background `0xFFF7FAF8`, white cards with border `0xFFE3EBE6`
and radius 16, FilledButton min height 48 / radius 12, inputs radius 12 with
16×14 padding, centred content width 600, list padding 20, spacing
8/12/16/20/24, section headings 20px bold, stat numbers 25–26px bold, and the
existing `StatusChip` colours (Removed is neutral grey, never red). Navigation
is dashboard shortcuts with normal page pushes — no bottom navigation, no
sidebar, no drawer. Reused components: `StatusChip`, `DonationCard`,
`EmptyState`, `showConfirmDialog`.

## 6. Known limitations

- **Tests were not executed.** No `flutter pub get`, `flutter analyze`, or
  `flutter test` run succeeded in the implementation environment (local
  execution was blocked by an environment execution-risk restriction on the
  working copies). Only static self-checks were performed (brace/paren
  balance, duplicate class names, reference checks). Compile errors, analyze
  issues, or test failures may exist despite those checks. **No test is
  claimed as passed.**
- In-memory single-session limitation: suspension is enforced at login and at
  every mutating call; there is no server session to revoke.
- No per-user activity overview and no registration dates (no data exists for
  them — omitted, not invented). No charts. No HTTP `/api/admin/*` endpoints
  (in-memory equivalents only). No Admin password change. No Admin user
  deletion — suspension is the SRS mechanism.
- Demo passwords are plain text in memory (Phase 1 prototype design).

## 7. Tests

`test/admin_test.dart` (37 tests) covers: valid/invalid Admin login, Donor and
NGO cannot access Admin, non-Admin cannot perform Admin mutations, suspended
account cannot authenticate, logout clears the session, dashboard statistics
match seeded shared data and update after data changes, user search/filters,
suspend/activate including all safeguards, donation search/filters, removal of
eligible donations and rejection of protected states, pending-request handling
on removal, removed donations remaining in history, request search/filters and
monitoring-only restrictions, profile view/edit/validation/logout, and widget
tests for every Admin screen at small and normal widths.

Existing tests in the branch: 19 Donor tests (`test/donor_test.dart`) + 9
widget tests (`test/widget_test.dart`) + 17 NGO/Admin tests
(`test/ngo_admin_test.dart`) + 4 validator tests (`test/validators_test.dart`).
Expected total when run: **~86 tests**. Existing Donor and NGO tests were not
weakened; the single deliberate exception is the Admin dashboard widget test
noted in §3.

## 8. Verify on Windows (VS Code PowerShell, from the project root)

```powershell
flutter pub get
flutter analyze
flutter test
flutter test test/admin_test.dart
```

`flutter analyze` is expected at 0 errors (plus the known pre-existing
`material.dart` deprecation infos from Flutter 3.50). Do not treat the
implementation as verified until these commands have actually run and passed.

## 9. Windows verification 2026-12-09 and test fixes (unpushed)

Anti ran the suite on Windows (Flutter 3.47.5, branch
`review-foodlink-admin` at `7d5996f`): **79 passed, 7 failed**.
Root causes found by independent investigation, all fixed in this workspace
on top of `7d5996f` (no commit/push yet — awaiting Anti's approval):

1. **Password test vs approved rule.** `ngo_admin_test.dart` expected a
   6-character donor password (`'short1'`) to be rejected under a global
   min-8 rule, but approved decision D5 sets Donor min-6 and NGO min-8, and
   `register()` already enforces exactly that. Test corrected: rejection
   uses a 5-character password, and a new case locks in that 6 characters
   is valid for a Donor but rejected for an NGO. UI validation
   (`auth_screen.dart`) and repository already agreed; no app code changed.
2. **Dashboard labels "not found".** `AdminDashboard` is a long `ListView`;
   at the default 800x600 test size its lower sections are never built, so
   the `NGOs` card and `Donations` heading were not in the tree. The
   labels and counts were present and correct — the tests now pump the
   dashboard in a tall (800x2000) viewport. Assertions unchanged.
3. **Users screen 2px overflow (and the same defect in the requests
   screen).** `ListTile` caps its trailing slot at 56px; the two stacked
   `StatusChip`s are 58px. Both `admin_users_screen.dart` and
   `admin_requests_screen.dart` now use a custom `Row` (avatar/info/chips)
   with the same visuals and navigation instead of `ListTile`. No other
   screen uses the two-chip trailing pattern.
4. **Duplicate "Log In".** Genuine UI, not a bug: the Admin auth screen
   shows `Log In` twice — AppBar title and submit button. The widget test
   now expects both for Admin (`findsWidgets`); `Sign Up` still expects
   one (its submit button reads `Create Account`).
5. **NGO pickup button — genuine bug, not just a scroll issue.**
   `DonorState.requestPickup` rejected every `Requested` donation, while
   `DonationModel.isEligible` (Available **or** Requested, not expired)
   lists Requested donations as available to NGOs — so the first NGO
   dashboard card (don-1, earliest deadline) offered a button that could
   never succeed. Fixed the guard to `!donation.isEligible`, matching the
   SRS rule that only one *approved* request reserves a donation. The
   test also scrolls the button into view first (`ensureVisible`).
   Reserved/expired/duplicate requests are still rejected, as before.

**After fixes — VM re-run (Flutter 3.50.2, Dart 3.14.2): `flutter test`
86/86 passed; `flutter analyze lib test`: 0 errors, 0 warnings, 67 infos
(all pre-existing: `material.dart` deprecation + `prefer_initializing_formals`).
`pubspec.lock` unchanged by the VM run. Anti should re-run the suite on
Windows (Flutter 3.47.5) to confirm before these fixes are pushed.
