# FoodLink — Requirements Traceability Matrix (SRS v2.0)

Source: `docs/requirements/FoodLink_SRS_Version_2.0.docx` (SRS v2.0, "Revised baseline for
team review and instructor approval"). Baseline audit: **2026-12-10**, branch `main`
@ `0d8d280`.

## Status legend

| Status | Meaning |
|---|---|
| ✅ Implemented | Meets the requirement, including server-side enforcement where the SRS requires it |
| 🟡 Partial (prototype) | UI or client-side logic exists in the in-memory Phase 1 prototype, but is missing fields or backend enforcement |
| ⚠️ Conflicts | Current code contradicts the v2.0 requirement and must be changed |
| ❌ Missing | Not implemented |

**Context:** the app is a Phase 1 **in-memory prototype** with no Firebase. Every Must that
says "backend", "server" or "trusted" is at best 🟡 until Cloud Functions and rules exist.
Evidence paths were checked during the audit. Update this file whenever a requirement's
status changes: give the file or test as evidence, and the date.

## 1. Functional requirements

### §5.1 Authentication and account management

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-01 | Must | Register donors/NGO reps via Firebase Auth | 🟡 | `lib/screens/auth_screen.dart`, `LocalAuthRepository.register` (in-memory; no Firebase) |
| FR-02 | Must | Sign in / sign out securely | 🟡 | `LocalAuthRepository.login/logout`; plain-text demo passwords |
| FR-03 | Must | Email verification + password reset | ❌ | No flows |
| FR-04 | Must | Role assigned/enforced by trusted server data; no self-assign Admin | 🟡 | `register()` refuses Admin; Guest Join screen states admins are provisioned; every admin operation checks the stored role in state (`_requireAdmin`), test `admin_workflow_test.dart` "Admin-only operations are refused". No server/custom claims yet (DEC-06, DEC-10) |
| FR-05 | Must | Role-specific navigation and dashboards | 🟡 | `dashboard_screen.dart`, `role_nav_shell.dart` (Donor/NGO/Admin) + `guest/guest_home_screen.dart` (Guest). Enforcement client-only |
| FR-06 | Should | View/update permitted profile details | 🟡 | `donor/edit_profile_screen.dart`, `ngo/ngo_profile_screen.dart`, `admin/admin_profile_screen.dart` |
| FR-07 | Must | Admin suspends/deactivates account **with recorded reason** | 🟡 | `suspendUser/activateUser(reason:)` require a reason; audit entry + user notification; reason dialog in `admin_user_details_screen.dart` (2026-12-10, `admin_workflow_test.dart`). In-memory only |
| FR-08 | Must | Suspended/disabled/unverified accounts blocked from restricted actions | 🟡 | `_requireNotSuspended`, login gate, `ngoRequestBlockedReason` (unverified/suspended NGOs cannot request; donors cannot approve them). Client/in-memory only |
| FR-09 | Must | Clear errors without revealing account existence | 🟡 | Needs review once Firebase Auth error mapping exists |

### §5.2 Donor profile and donation management

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-10 | Must | Create listing: name, category, qty, unit, deadline, pickup availability, general area, notes | 🟡 | `donor/donation_form.dart`, `DonorState.createDonation`/`_validateListing` (field lengths, unit, window must end in future); area relabelled "General pickup area" — exact address only after approval. Client/in-memory only (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-11 | Must | Divisible vs single-lot flag | 🟡 | `DonationModel.divisible` (explicit choice in the form) now drives allocation: several approvals for divisible donations, one for single-lot (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-12 | Must | Food info: type/state, prep/packaging time, storage, ingredients/allergens, packaging condition, safety declaration | 🟡 | `models/food_info.dart`, `DonationModel.foodInfo/declarationAccepted`, form "Food details" section + declaration checkbox. Free-text values; category-specific fields wait on DEC-02; declaration wording interim pending DEC-07 (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-13 | Should | Upload photos with type/size validation | ❌ | `DonationModel.photoRefs` ready in the model; picker/camera UI and validation blocked by DEC-19 (types, sizes, count, `image_picker` dependency) |
| FR-14 | Must | Donor views own listings, quantities, requests, statuses | 🟡 | Details: total / open / reserved / collected / requested quantities, every approved pickup, partial-stage chip (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-15 | Must | Edit/cancel only when status and reservation permit | 🟡 | `DonorState.canEditOrCancel`: owner only, Available/Requested, and no approved allocation; quantity not below a pending request (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-16 | Must | See requests incl. NGO identity/**verification status**, qty, proposed time | 🟡 | `UserModel.verificationStatus` + `ngoVerificationLabel` shown on request cards/details; every NGO is "Not verified" until FR-20–FR-25 exist |
| FR-17 | Must | Approve/reject with rejection reason | 🟡 | `rejectRequest(reason:)` optional reason (dialog with suggestions), shown to donor and in NGO notification; approval re-checks quantity (BR-05). Not atomic/server (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-18 | Must | Confirm/update pickup window + authorized pickup instructions after approval | 🟡 | `DonorState.confirmPickup`, `donor/pickup_coordination_screen.dart`, `approved_pickup_card.dart`; stored on request as `confirmedPickupTime`/`pickupInstructions` (excluded from `toMap`) (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-19 | Should | Chronological history of donation/request events | 🟡 | History now shows actor, transition and reason (`HistoryTimelineEntry`); in-memory only (2026-12-10, `test/donor_workflow_test.dart`) |

### §5.3 NGO verification and organization profile

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-20 | Must | Org profile: name, contact person, official contacts, address/area, service area, description | 🟡 | `NgoWorkflow.updateNgoOrganizationProfile` (all fields required + validated), `ngo_profile_screen.dart` edit form, completeness checklist (2026-12-10, `ngo_workflow_test.dart`) |
| FR-21 | Must | Submit verification info/documents | 🟡 | `ngo_verification_screen.dart`, `submitVerification` / `saveVerificationDraft`; documents are **selected names only, not uploaded** (needs Storage + DEC-19) (2026-12-10, `ngo_workflow_test.dart`) |
| FR-22 | Must | States Draft / Pending Review / Verified / Rejected / Suspended | 🟡 | `NgoVerificationStatus` on the user record; transitions validated in `submitVerification` / `reviewNgoVerification` |
| FR-23 | Must | Admin approve/reject with reason, reviewer, timestamp | 🟡 | `reviewNgoVerification` records reviewer, time, reason; `admin/admin_verification_screens.dart` queue + review (2026-12-10, `ngo_workflow_test.dart`, `guest_admin_ui_test.dart`). Who may approve: DEC-06 pending (any admin in prototype) |
| FR-24 | Must | Live requests restricted to verified active NGOs | 🟡 | `requestPickup` → `ngoRequestBlockedReason`; `approveRequest` re-checks the requester (TC-03 equivalent in `ngo_workflow_test.dart`). Not server-enforced |
| FR-25 | Should | NGO sees status/rejection reason; resubmit | 🟡 | `NgoVerificationStatusCard`, resubmission increments `submissionCount`; decision notification (2026-12-10, `ngo_workflow_test.dart`) |

### §5.4 NGO discovery and pickup requests

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-26 | Must | Verified NGO browses eligible listings without private contacts/addresses | 🟡 | `ngo_browse_donations_screen.dart`, `ngoAvailableDonations` (excludes listings under review); unverified NGOs may browse but not request (banner). Cards show general area only |
| FR-27 | Must | Filter by category, deadline, area, **quantity, pickup availability** | 🟡 | `DonorState.filterNgoDonations` (search, category, area, deadline, min quantity, `PickupAvailability`) |
| FR-28 | Must | Earliest safe-use deadline first, shown clearly | 🟡 | Sorted by deadline; `DeadlinePill`/`DeadlineRing` |
| FR-29 | Must | Details for suitability: food info, qty, storage, photos, window | 🟡 | `ngo_donation_details_screen.dart` shows `FoodInfo`, quantities, window; photos blocked by FR-13/DEC-19 |
| FR-30 | Must | Request with quantity + proposed pickup time | 🟡 | `ngo/ngo_request_pickup_screen.dart`, `DonorState.requestPickup` |
| FR-31 | Must | Reject unavailable/expired/cancelled/insufficient requests | 🟡 | Client-side checks in `requestPickup` |
| FR-32 | Must | NGO views own requests, cancels pending **with reason** | 🟡 | `ngo_my_requests_screen.dart`, `cancelPickupRequest(reason:)` requires a reason |
| FR-33 | Should | Reschedule request requiring donor confirmation | 🟡 | NGO `proposeReschedule` (`ngo_actions.dart`) → donor `respondToReschedule` (`guest_admin_ui_test.dart` cross-role workflow) |

### §5.5 Reservation, quantity allocation and status management

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-34 | Must | Track total, reserved, collected, remaining quantities | 🟡 | `quantitiesFor` / `remainingQuantity` from per-request allocations and recorded collected quantities (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-35 | Must | Atomic backend allocation limits | 🟡 | Checks + update in one synchronous `approveRequest` step; conflicting-approval test. Real atomicity needs a Functions transaction |
| FR-36 | Must | Divisible: multiple approvals within quantity | 🟡 | `approveRequest` allows several allocations while they fit; same NGO cannot hold two (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-37 | Must | Non-divisible: max one active approval | 🟡 | Enforced for single-lot donations only (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-38 | Must | Separate donation and request statuses; validate transitions | ⚠️ | Separate enums exist, but neither matches §6.2/§6.3 (see §4) |
| FR-39 | Must | Record actor, timestamp, prev/new state, reason | 🟡 | `DonationHistoryModel.actorName/fromStatus/toStatus/reason` written for donor, NGO and admin transitions; not immutable/server (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-40 | Must | No Delivered before Collected | 🟡 | `markRequestDelivered` checks client-side |
| FR-41 | Must | No success shown until backend confirms | 🟡 | Synchronous in-memory calls; will need async handling |

### §5.6 Pickup coordination and exception handling

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-42 | Must | Show confirmed window + authorized pickup details to both parties | 🟡 | Donor `ApprovedPickupCard`; NGO `_PickupCoordinationCard` in `ngo_request_details_screen.dart` (only after donor confirmation). Admin request view deliberately omits instructions (BR-15) |
| FR-43 | Must | NGO records collection, time, **actual quantity** | 🟡 | `ngo_collection_screen.dart` → `markRequestCollected(actualQuantity:, collectedAt:)`; over-collection refused (TC-14 equivalent, `ngo_workflow_test.dart`) |
| FR-44 | Should | One-time pickup code (DEC-03) | ❌ | Blocked by DEC-03. Interim confirmation process: donor-confirmed pickup (FR-18) + NGO-recorded collection |
| FR-45 | Must | Cancel approved pickup with reason; notify; release per rules | 🟡 | `cancelApprovedPickup` from donor and NGO screens (`ngo_actions.dart`); reason required, other party notified, allocation released. Cut-off rules blocked by DEC-04 |
| FR-46 | Should | No-show reporting | 🟡 | `reportNoShow` (either participant, after the scheduled time, neutral, once); Donor UI button + notice. Stored as a report on the request; a No-show *status* waits on DEC-12 (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-47 | Should | Rescheduling accepted by other party | 🟡 | `proposeReschedule` / `respondToReschedule` in both Donor and NGO UIs |
| FR-48 | Must | Automatic expiry of donations/requests; release reservations | 🟡 | `processExpiry` (runs before every state operation): pending requests lapse with an expiry marker, donor + NGOs notified, listing closed. Approved reservations kept for an outcome (cut-off policy DEC-04); no scheduled job until Cloud Functions (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-49 | Should | Record food rejected at collection with reason | 🟡 | `refuseAtCollection` + `ngo_collection_screen.dart`; donor and admins notified (2026-12-10, `ngo_workflow_test.dart`) |

### §5.7 Distribution and impact records

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-50 | Must | Record distribution completion + quantity distributed | 🟡 | `ngo_distribution_screen.dart` → `markRequestDelivered(distributedQuantity:)` |
| FR-51 | Must | Remaining quantity + exception reason | 🟡 | `remainingQuantity` + `DistributionException` required when not fully distributed; sum ≤ collected (TC-15 equivalent, `ngo_workflow_test.dart`) |
| FR-52 | Should | Distribution date + aggregate beneficiary count | 🟡 | `distributedAt`, `beneficiaryCount` entered on the distribution screen; `ngoImpact` and admin `platformReport` aggregate it |
| FR-53 | Must | History of completed/cancelled/expired/disputed per participant | 🟡 | Donor history; `ngo_history_screen.dart` with stage/period filters + per-request timeline. "Disputed" is derived from open transaction reports and shown on request details (DEC-12 interim) |
| FR-54 | Should | Admin aggregate measures (listed/collected/distributed qty, expired/cancelled) | 🟡 | `platformReport` (per-unit quantities, counts, people served, date filter) + `admin/admin_insight_screens.dart` Reports (2026-12-10, `admin_workflow_test.dart`) |

### §5.8 Notifications

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-55 | Must | In-app notifications for key events | 🟡 | `_notify` for request/approval/rejection/schedule/cancel/collect/deliver/expiry/verification/moderation/issue updates; admin alerts via `_notifyAdmins` (verification, issues, no-show, refusal) |
| FR-56 | Should | FCM push | ❌ | — |
| FR-57 | Must | View + mark read | 🟡 | Donor, NGO (tab) and Admin (`AdminNotificationsScreen`, dashboard bell + badge) share `DonorNotificationsScreen`; recipient-only mark read |
| FR-58 | Must | Notification failure does not corrupt transactions | 🟡 | `_notify` runs after the state change and swallows its own errors (in-memory); real guarantee is a Functions design rule |
| FR-59 | Must | No private address/verification data in notification text | 🟡 | Notification bodies use names/food only; test asserts pickup instructions never appear (2026-12-10, `test/donor_workflow_test.dart`) |

### §5.9 Complaints, moderation and reputation

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-60 | Should | Report donation/account/transaction issue | 🟡 | `submitIssueReport` (participation checked); shared report screens reachable from NGO profile/dashboard/request and Donor profile (2026-12-10, `ngo_workflow_test.dart`) |
| FR-61 | Should | Admin reviews reports, records resolution | 🟡 | `startIssueReview`, `addIssueNote`, `resolveIssue`, `dismissIssue`; `admin/admin_issue_screens.dart`; reporter notified and sees the outcome (2026-12-10, `admin_workflow_test.dart`, `guest_admin_ui_test.dart`) |
| FR-62 | Must | Admin hides/removes listings with reason + action history | 🟡 | `hideDonation`/`restoreDonation` ("Under review" flag, DEC-12 interim) and `removeDonation(reason:)`; audit + donor notification (2026-12-10, `admin_workflow_test.dart`) |
| FR-63 | Could | Ratings/reviews after completed transaction | ❌ | — |

### §5.10 Administration

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-64 | Must | View/search users, verifications, donations, requests, complaints | 🟡 | Users/Donations/Requests tabs + verification queue + issue queue, each with search/filters |
| FR-65 | Must | Approve/reject/suspend NGO verification with reason + audit | 🟡 | `reviewNgoVerification` (reason required for reject/suspend) + audit entry + verification history on the review screen |
| FR-66 | Must | Suspend/reactivate accounts with reason | 🟡 | Reason required for both; audited; user notified |
| FR-67 | Should | Moderate reported listings and complaints | 🟡 | Donation details list related reports with hide/remove actions; issue review flow |
| FR-68 | Must | Audit log of sensitive admin actions and important transaction changes | 🟡 | `models/audit_log_model.dart`, append-only `_auditLog` fed by every history event and admin action; admin-only `auditLog()` + `AdminAuditLogScreen`. **In-memory, not tamper-proof, not server-written** |
| FR-69 | Should | Operational dashboard + impact summary | 🟡 | `admin_dashboard.dart`: needs-attention, platform tiles (verifications, NGOs, active listings, completed pickups, open issues), recent activity; Reports screen |

### §5.11 Guest and general information

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-70 | Should | Welcome/about explaining purpose and process | 🟡 | `welcome_screen.dart` + Guest Home / How it works (`guest/guest_home_screen.dart`) |
| FR-71 | Must | General food-safety guidance + "does not certify food as safe" | 🟡 | Guest Food safety tab, `FoodSafetyNote`, `FoodSafetyCard`. Local legal wording pending DEC-07 |
| FR-72 | Must | Guests directed to register/login before private info/actions | 🟡 | Guest area reads no shared data; locked cards open a sign-in sheet; state refuses signed-out actions (`guest_admin_ui_test.dart`). Real enforcement needs Firestore rules |

## 2. Non-functional requirements

| ID | Requirement | Status | Notes |
|---|---|---|---|
| NFR-01 Usability | Consistent nav, labels, status text, destructive confirmation | 🟡 | `RoleNavShell`, `showConfirmDialog`, status chips with labels; usability walkthrough not done |
| NFR-02 Security | Firebase Auth + Rules + trusted functions | ❌ | No Firebase |
| NFR-03 Privacy | Private address/contacts/verification files restricted | 🟡 | Prototype boundaries: pickup instructions only on the approved request (donor + NGO), verification records readable by that NGO and admins only (`verificationFor`), issue reports by reporter/admin only. No rules/Storage yet |
| NFR-04 Data integrity | Server-validated quantities/ownership/transitions | ❌ | Client-side only |
| NFR-05 Performance | Responsive; paginate large lists | ❌ | No pagination; no baseline |
| NFR-06 Reliability | Clear errors; no unconfirmed success | 🟡 | `showDonorSnack` errors; no network layer |
| NFR-07 Compatibility | Android emulator + a physical device | ❌ | No recorded evidence |
| NFR-08 Maintainability | UI / state / Firebase / validation / workflows separated | 🟡 | Repos + state separated; `DonorState` is a 1.2k-line god object |
| NFR-09 Validation | Client **and** backend validation | 🟡 | `core/utils/validators.dart` + state checks; no backend |
| NFR-10 Auditability | Actor, timestamp, action, record ref | 🟡 | `AuditLogEntry` (actor id/name/role, action, target, from/to, reason, time) for every history event and admin action; in-memory only |
| NFR-11 Accessibility | Contrast, targets, scalable text, labels | 🟡 | Tokens documented as WCAG AA; Donor motion honours the platform reduced-motion setting (`DonorMotion`, `test/donor_motion_test.dart`, 2026-12-10); no formal review |
| NFR-12 Localization readiness | Centralized strings | 🟡 | `lib/core/strings/` (`donor_strings`, `ngo_strings`, `admin_strings`, `guest_strings`); older screens and `DonorState` messages still inline |
| NFR-13 Backup/recovery | Documented Firebase export/restore | ❌ | Depends on DEC-05 |
| NFR-14 Data retention | Retention/deletion rules | ❌ | Not defined (DEC-15) |
| NFR-15 Documentation | Setup, Firebase config, data model, rules, deploy, tests | 🟡 | `docs/` structure created 2026-12-10; `README.md` outdated |

## 3. Business rules and acceptance tests

| BR | Status | Notes |
|---|---|---|
| BR-01 | 🟡 | `_validateListing`: qty > 0, unit, deadline in future, window end > start and in the future (client/in-memory) |
| BR-02 | 🟡 | `isEligible` filter (client) |
| BR-03 | 🟡 | Safety notes present; wording to verify |
| BR-04 | 🟡 | `ngoRequestBlockedReason` on request and approval (client/in-memory) |
| BR-05 | 🟡 | `requestPickup` and `approveRequest` check 0 < q ≤ unallocated quantity |
| BR-06 | 🟡 | Several approvals for divisible donations within the quantity (2026-12-10, `test/donor_allocation_test.dart`) |
| BR-07 | 🟡 | One approval for non-divisible donations |
| BR-08 | 🟡 | Single synchronous in-memory step; needs Cloud Functions transactions |
| BR-09 | 🟡 | Pending does not reserve (matches MVP default; DEC-04 to confirm) |
| BR-10 | ❌ | No scheduling or final-outcome enforcement |
| BR-11 | 🟡 | `markRequestDelivered` refuses an uncollected allocation (client/in-memory) |
| BR-12 | 🟡 | Collected ≤ approved and distributed ≤ collected enforced per allocation; admin correction not built |
| BR-13 | 🟡 | Reasons required for donor/NGO cancellations, admin suspension/reactivation, removal, hiding and verification rejection/suspension |
| BR-14 | 🟡 | `processExpiry` at the safe-use deadline; pickup cut-off policy waits on DEC-04 |
| BR-15 | 🟡 | Private pickup details only on the approved request, shown to donor (and later NGO); listings show the general area only |
| BR-16 | 🟡 | Append-only in-memory audit log; issue and verification histories kept. Not immutable/server-written |
| BR-17 | ❌ | No reviews |
| BR-18 | 🟡 | `beneficiaryCount` is an aggregate integer only; no identities stored |

TC-01…TC-24 (SRS §14) have **no automated coverage against Firebase yet**. The 249
in-memory prototype tests (`test/*.dart`, 2026-12-10) exercise client-side equivalents
of TC-02 (NGO cannot self-verify), TC-03, TC-04, TC-05, TC-06 (guest/other-party privacy),
TC-07, TC-08, TC-09/TC-10 (sequential, not concurrent), TC-11, TC-13, TC-14, TC-15,
TC-17, TC-19, TC-20, TC-22 and TC-23. None of these is a security-rules or emulator test:
TC-01, TC-16, TC-18, TC-21 and real concurrency (TC-09) need Firebase. New suites:
`ngo_workflow_test.dart`, `admin_workflow_test.dart`, `guest_admin_ui_test.dart`.

## 4. Status model gap (FR-38, SRS §6.2/§6.3)

| SRS v2.0 donation status | Current `DonationStatus` |
|---|---|
| Draft | — (none) |
| Available | `available` |
| Partially Reserved | — |
| Reserved | `reserved` |
| Partially Collected | — |
| Collected | `collected` |
| Completed | ~ `delivered` (name differs) |
| Expired | computed `isExpired` (not a stored status) |
| Cancelled | `cancelled` |
| Under Review | interim `DonationModel.underReview` flag next to the stored status (FR-62 hide/restore); DEC-12 pending |
| (not in SRS) | `requested`: UI state "has pending requests" |

| SRS v2.0 request status | Current |
|---|---|
| Pending / Approved / Rejected / Cancelled | `PickupRequestStatus` ✔ |
| Scheduled, Collected, Delivered, Expired, No-show, Disputed | not stored: Scheduled = donor-confirmed pickup, Collected/Delivered from allocation outcomes (`NgoRequestStage`), Expired = Cancelled + `expiredAt`, No-show = report on the request, Disputed = open transaction issue report (`isDisputed`). DEC-12 pending |

How to migrate these is a pending decision (DEC-12).

## 5. v1.0 → v2.0 ID mapping for existing code comments (inferred)

Code comments cite SRS v1.0 IDs. The table below is **inferred** from the comment
context and SRS v2.0 Appendix A. Confirm against v1.0 if exact wording matters.

| v1.0 ID as used in code | Code context | Likely v2.0 equivalent |
|---|---|---|
| FR-03 | role dashboard dispatcher | FR-05 |
| FR-08 | donor may edit/cancel while editable | FR-15 |
| FR-10 | pickup-request decisions | FR-17 |
| FR-11 | donation history | FR-19 |
| FR-15 | NGO cancels own request | FR-32 |
| FR-15–FR-18 | NGO request stages / collected / delivered | FR-40, FR-43, FR-50 |
| FR-19 | eligible donations for browsing | FR-26, BR-02 |
| FR-20 | earliest-deadline sorting | FR-28 |
| FR-22 | at most one active approved request | FR-37, BR-07 |
| FR-23/24 | approve/reject state changes | FR-17, FR-38 |
| FR-26/27 | admin users / moderation | FR-64, FR-66, FR-62 |
| §5 | status enums | §6.2 / §6.3 |
