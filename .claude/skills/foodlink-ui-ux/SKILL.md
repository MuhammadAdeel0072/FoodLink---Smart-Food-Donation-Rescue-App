---
name: foodlink-ui-ux
description: Preserve and extend the FoodLink "Warm Rescue" design consistently across the Donor, NGO and Admin screens. Use whenever creating or modifying any screen, widget, navigation, colours, spacing, copy, empty, error or loading states, or when reviewing UI changes.
---

# FoodLink UI/UX

## 1. Default stance: preserve

The existing design is intentional (commits b503203, 27837b5, b996543, 0d8d280). **Don't
restyle, re-layout, rename tabs, change colours or change animations** unless the task
explicitly requires it or the user approves. If a requirement needs a visual change,
propose it and wait for approval.

## 2. Design system

**Tokens:** `lib/core/theme/donor_theme.dart`. Always use the tokens and never hard-code
hex values in new code.
- `DonorColors`: primary `0xFF176B45`, primaryDark, deep, secondary `0xFF36A66A`,
  primarySoft, background `0xFFF8F8F2`, surface, surfaceAlt, line, ink, muted, subtle,
  accent (soft gold, small highlights only), danger, warning, info, violet, teal, neutral,
  each with a `*Soft` pair.
- `DonorSpace`: 4-based scale (xs 4 … xxxl 32), page padding 20, maxContentWidth 640,
  buttonHeight 52.
- `DonorRadius`: control 14, inner 16, card 20, pill.
- `DonorShadows`: layered soft shadows.
- Legacy: `lib/app.dart` ThemeData (`0xFF16845B`) and `lib/core/theme/app_colors.dart`.
  Don't spread these further, and don't delete them without approval.

**Components** (reuse before creating):
- `widgets/donor/donor_components.dart`: `DonorBody`, `DonorCard`, `DonorSectionHeader`,
  `DonorCountBadge`, `DonorStatusChip`/`DonorStatusStyle`, `DeadlineRing`,
  `DeadlinePill`, `CategoryAvatar`, `InitialsAvatar`, `DonorInfoRow`, `DonorMetaLine`,
  `DonorNotice`, `FoodSafetyNote`, `DonorStatCard`, `DonationProgress`,
  `DonorEmptyState`, `showDonorSnack`.
- `widgets/donor/donor_cards.dart`: `DonorDonationCard`, `DonorRequestCard`, `DonorFilterBar`.
- `widgets/ngo/ngo_widgets.dart`: `NgoPage`, `NgoStageChip`, `NgoSectionTitle`,
  `NgoStatTile`/`NgoStatGrid`, `NgoInfoRow`, `NgoDonationCard`, `NgoRequestCard`,
  `NgoStageTimeline`, `FoodSafetyCard`.
- Shared: `status_chip.dart`, `empty_state.dart`, `confirm_dialog.dart` (`showConfirmDialog`),
  `donation_card.dart`, `admin_stat_card.dart`, `common/app_text_field.dart`,
  `common/button_loading.dart`, `common/section_header.dart`.

**Navigation:** `widgets/role_nav_shell.dart` (`RoleNavShell` + `IndexedStack`).
- Donor: Home · My Donations · ⊕ raised green create button · Pickup Requests · Profile
- NGO: Home · Browse · My Requests · History · Profile
- Admin: Dashboard · Users · Donations · Requests · More

Detail screens are pushed with `MaterialPageRoute` above the shell, so they don't show
the bottom bar. New features go into existing tabs or pushed screens. Don't add tabs
without approval.

## 3. SRS UX rules (§11.1, NFR-01, NFR-11, FR-71)

- Green is the primary action colour. Destructive actions use `danger` and **always
  ask for confirmation** (cancellation, suspension, removal).
- Status is shown with a label (and an icon where useful). **Never use colour alone.**
- Every data screen has **loading, empty, offline, error and success** states. Show
  success only after the backend confirms.
- Keep form input after recoverable failures.
- Ask for notification and location permissions only when the feature is first used,
  and explain why.
- Public listing cards never show exact address or private phone. Show the general area
  only.
- The food-safety disclaimer ("FoodLink does not certify food as safe") appears wherever
  food is listed, browsed or accepted. Deadline ranking is informational (BR-03).
- Accessibility: ≥ 48 dp targets, AA contrast (use `ink`/`muted`, never `subtle` for
  body text), `Semantics` labels on icon-only buttons, layouts that survive 1.3× to 2×
  text scale and 320 dp width.

## 4. Role screen inventory (SRS §11.2–11.4)

Use this list to place new features:
- Donor: dashboard, create/edit form (food info, divisibility, deadline, window, photos),
  My Donations and detail with history, request review with NGO verification indicator,
  pickup coordination with private details after approval, notifications, profile.
- NGO: org profile, verification submit/status, discovery with filters, details,
  request form, My Requests (all §6.2 states), collection and distribution forms,
  notifications, history, profile.
- Admin: secure sign-in and dashboard, verification queue and document review, users,
  listing moderation, complaints/disputes, monitoring and audit, impact summary. The
  admin area stays mobile-only (no web admin).

## 5. Workflow for a UI change

1. Find the nearest existing screen in the same role and copy its structure.
2. Use tokens and components only. If you need a new component, put it in that role's
   widget file, named in the same style.
3. Check the other two roles for the same pattern so all three stay consistent.
4. Add or extend widget tests (`test/*_ui_test.dart`, `widget_test.dart`) for key states.
5. Run `flutter analyze --no-pub lib test` and `flutter test --no-pub`.
6. Describe the visible change in words for the user. Offer a screenshot run with the
   `run` skill if useful.
