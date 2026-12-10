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
| DEC-05 | Firebase environment separation (dev/prod), billing plan (Cloud Functions and scheduled jobs need Blaze), backup approach, deployment owner | SRS App. B; §8.3, NFR-13 | Any real Firebase project, Functions, deployment | **PENDING USER DECISION** |
| DEC-06 | Administrator account provisioning process and who may approve NGOs | SRS App. B; §13.1 | Admin claims, `reviewNGOVerification` | **PENDING USER DECISION** |
| DEC-07 | Local food-handling guidance and legal obligations for the pilot | SRS App. B; §2.3 | Safety copy (FR-71), declaration text (FR-12) | **PENDING USER DECISION** |
| DEC-08 | Flutter state management going forward: keep `ChangeNotifier`/`DonorState`, split into per-feature notifiers, or adopt a package (Provider, Riverpod, Bloc…) | Audit; NFR-08 | Async/Firebase migration | **PENDING USER DECISION** |
| DEC-09 | Cloud Functions language (TypeScript or JavaScript), Node runtime version and region | Audit; §8.1 | `functions/` scaffold | **PENDING USER DECISION** |
| DEC-10 | Role source of truth: Auth custom claims, server-written `users/{uid}.role`, or both (claims mirrored) | Audit; FR-04, §13.1 | Security rules, Functions auth checks | **PENDING USER DECISION** |
| DEC-11 | What to do with the untracked `legacy/` folder (keep untracked, exclude from analyzer, move outside the repo, delete, or commit). It currently causes 61 `flutter analyze` errors | Audit | Clean analyzer baseline | **PENDING USER DECISION** |
| DEC-12 | Migration of status enums to SRS §6.2/§6.3 (handling of `requested`, `delivered`, `removed`; whether Draft is used; stored vs computed Expired) | Audit; FR-38 | Data model, all workflow code and tests | **DECIDED 2026-12-10** (see Decision log) |
| DEC-13 | Commit policy for Firebase client config (`android/app/google-services.json`, `lib/firebase_options.dart`) | Audit; §18 "without committing secrets" | `flutterfire configure` | **PENDING USER DECISION** |
| DEC-14 | The existing uncommitted `pubspec.lock` change (removes transitive `listen`, changes `test_api` 0.7.14 → 0.7.12): keep and commit separately, or leave | Audit (pre-existing user change) | Clean commits | **PENDING USER DECISION** |
| DEC-15 | Data retention/deletion rules for inactive accounts, reports, verification files and transaction history | NFR-14, §13.2 | Account deletion flows, Storage lifecycle | **PENDING USER DECISION** |
| DEC-16 | Branch strategy: GitHub default branch (`origin/HEAD` → `iqtedar`) vs development target `main`; PR base branch; branch protection on `main` | Audit | PRs, CI | **PENDING USER DECISION** |
| DEC-17 | Theme consolidation: legacy `ThemeData` in `lib/app.dart` (`0xFF16845B`) and `lib/core/theme/app_colors.dart` vs the Warm Rescue `DonorTheme` (`0xFF176B45`) | Audit; §11.1 | Any global theming change | **PENDING USER DECISION** |
| DEC-18 | Handling of prototype demo accounts and seed data after the Firebase migration (for example emulator-only fictional seed, labelled demo accounts in a dev project) | Audit; §2.4, §18 | Seed scripts, auth migration | **PENDING USER DECISION** |
| DEC-19 | Allowed upload content types and maximum sizes for donation photos and verification documents; max photos per donation | Audit; FR-13, FR-21, §13.3 | Storage rules, upload UI | **DECIDED 2026-12-10** (see Decision log) |
| DEC-20 | Where Donor notifications live: bell with unread badge in the Donor dashboard app bar (current interim, no new tab) vs a bottom-bar destination | Donor implementation (2026-12-10); FR-57 | `donor_dashboard_screen.dart`, `role_nav_shell.dart` | **PENDING USER DECISION** |
| DEC-21 | Guest scope beyond SRS §3: whether guests may see anonymised listing summaries (category, general area, deadline) or aggregate impact figures. The current Guest area shows neither and reads no shared data | All-roles implementation (2026-12-10); §3, FR-70 – FR-72 | `guest/guest_home_screen.dart`, future Firestore rules | **PENDING USER DECISION** |

## Interim implementation while decisions are pending (2026-12-10)

These are reversible prototype choices, not decisions. Each one is replaced
once the matching decision is recorded.

- **DEC-07:** the declaration text is interim (`DonorStrings.declarationText`).
- **DEC-02:** the existing 8 categories; food details are free text with no
  category-specific rules.
- **DEC-06:** any signed-in administrator may review NGO verifications and
  create further admin accounts in this prototype. Public registration can
  never create an Administrator. Real provisioning (custom claims, who may
  approve NGOs) waits on DEC-06 and DEC-10.
- **DEC-21:** the Guest area follows SRS §3 literally (welcome/about, how it
  works, safety guidance, register/sign in).
- **DEC-18 (Phase C, user-directed):** the login form has no demo shortcut or
  credential list. The seeded accounts are flagged `isSampleAccount` and are
  reached only through the separate "Demo preview (sample data)" entry on the
  welcome screen, which signs in to a sample account only, refuses a
  suspended one, and shows a "Demo preview · sample data" banner. Sample NGOs
  stay "Verified (demo)". Their plain-text passwords still exist in memory
  (normal login and tests use them). What happens to sample data in the
  Firebase phase is still **PENDING** under DEC-18.
- **Phase C validation rules (reversible, SRS is silent on the details):**
  names 2–80 characters; donor phone optional but validated, NGO phone
  required; passwords at least 6 (donor) / 8 (NGO, admin) characters with a
  letter and a number and no leading or trailing space; the duplicate-email
  message does not describe the existing account (FR-09).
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

## Decision log

Record each decision when it is made:

```
### DEC-xx — <title>
- Decision:
- Decided by / date:
- Rationale:
- Affected requirements / docs updated:
```

_No decisions recorded yet._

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
