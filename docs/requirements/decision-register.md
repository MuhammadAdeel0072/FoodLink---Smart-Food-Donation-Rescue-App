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
| DEC-03 | Implement one-time pickup-code confirmation in the academic release, or leave it as a Should | SRS App. B; FR-44 | `confirmCollection` design | **PENDING USER DECISION** |
| DEC-04 | Reservation policy for pending requests (MVP default per BR-09 is *no hold*), and exact expiry/cancellation cutoffs | SRS App. B; BR-09, BR-14, FR-45, FR-48, §6.4 | Allocation functions, `expireDonations` | **PENDING USER DECISION** |
| DEC-05 | Firebase environment separation (dev/prod), billing plan (Cloud Functions and scheduled jobs need Blaze), backup approach, deployment owner | SRS App. B; §8.3, NFR-13 | Any real Firebase project, Functions, deployment | **PENDING USER DECISION** |
| DEC-06 | Administrator account provisioning process and who may approve NGOs | SRS App. B; §13.1 | Admin claims, `reviewNGOVerification` | **PENDING USER DECISION** |
| DEC-07 | Local food-handling guidance and legal obligations for the pilot | SRS App. B; §2.3 | Safety copy (FR-71), declaration text (FR-12) | **PENDING USER DECISION** |
| DEC-08 | Flutter state management going forward: keep `ChangeNotifier`/`DonorState`, split into per-feature notifiers, or adopt a package (Provider, Riverpod, Bloc…) | Audit; NFR-08 | Async/Firebase migration | **PENDING USER DECISION** |
| DEC-09 | Cloud Functions language (TypeScript or JavaScript), Node runtime version and region | Audit; §8.1 | `functions/` scaffold | **PENDING USER DECISION** |
| DEC-10 | Role source of truth: Auth custom claims, server-written `users/{uid}.role`, or both (claims mirrored) | Audit; FR-04, §13.1 | Security rules, Functions auth checks | **PENDING USER DECISION** |
| DEC-11 | What to do with the untracked `legacy/` folder (keep untracked, exclude from analyzer, move outside the repo, delete, or commit). It currently causes 61 `flutter analyze` errors | Audit | Clean analyzer baseline | **PENDING USER DECISION** |
| DEC-12 | Migration of status enums to SRS §6.2/§6.3 (handling of `requested`, `delivered`, `removed`; whether Draft is used; stored vs computed Expired) | Audit; FR-38 | Data model, all workflow code and tests | **PENDING USER DECISION** |
| DEC-13 | Commit policy for Firebase client config (`android/app/google-services.json`, `lib/firebase_options.dart`) | Audit; §18 "without committing secrets" | `flutterfire configure` | **PENDING USER DECISION** |
| DEC-14 | The existing uncommitted `pubspec.lock` change (removes transitive `listen`, changes `test_api` 0.7.14 → 0.7.12): keep and commit separately, or leave | Audit (pre-existing user change) | Clean commits | **PENDING USER DECISION** |
| DEC-15 | Data retention/deletion rules for inactive accounts, reports, verification files and transaction history | NFR-14, §13.2 | Account deletion flows, Storage lifecycle | **PENDING USER DECISION** |
| DEC-16 | Branch strategy: GitHub default branch (`origin/HEAD` → `iqtedar`) vs development target `main`; PR base branch; branch protection on `main` | Audit | PRs, CI | **PENDING USER DECISION** |
| DEC-17 | Theme consolidation: legacy `ThemeData` in `lib/app.dart` (`0xFF16845B`) and `lib/core/theme/app_colors.dart` vs the Warm Rescue `DonorTheme` (`0xFF176B45`) | Audit; §11.1 | Any global theming change | **PENDING USER DECISION** |
| DEC-18 | Handling of prototype demo accounts and seed data after the Firebase migration (for example emulator-only fictional seed, labelled demo accounts in a dev project) | Audit; §2.4, §18 | Seed scripts, auth migration | **PENDING USER DECISION** |
| DEC-19 | Allowed upload content types and maximum sizes for donation photos and verification documents; max photos per donation | Audit; FR-13, FR-21, §13.3 | Storage rules, upload UI | **PENDING USER DECISION** |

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
