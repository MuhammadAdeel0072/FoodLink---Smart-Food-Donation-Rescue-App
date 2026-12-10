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
| FR-01 | Must | Register donors/NGO reps via Firebase Auth | 🟡 | Local only: `auth_screen.dart` + `InMemoryLocalAuthRepository.register`. Phase C: shared field rules in `Validators` (name 2–80, email, phone optional for donors / required for NGOs, password ≥ 6/8 with a letter and a number), `AccountFieldError` shown beside the field, input kept, nothing stored on failure, unique IDs. **No Firebase Auth; not secure** (Phase C, 2026-12-10, `test/phase_c_test.dart`) |
| FR-02 | Must | Sign in / sign out securely | 🟡 | `LocalAuthRepository.login/logout`; plain-text sample passwords in memory. Phase C: the login form is login only (no demo shortcut, no credential list, no misleading role selector). **Not secure authentication** (Phase C, 2026-12-10, `test/phase_c_test.dart`) |
| FR-03 | Must | Email verification + password reset | ❌ | No flows |
| FR-04 | Must | Role assigned/enforced by trusted server data; no self-assign Admin | 🟡 | `register()` refuses Admin; admin operations check the stored role (`_requireAdmin`). Phase C: profile edits cannot change role, status, verification or the sample flag (`copyWith` has no sample parameter); demo sessions keep every role check. Client-side only, no custom claims (Phase C, 2026-12-10, `test/phase_c_test.dart`) |
| FR-05 | Must | Role-specific navigation and dashboards | 🟡 | `dashboard_screen.dart`, `role_nav_shell.dart` (Donor/NGO/Admin) + `guest/guest_home_screen.dart` (Guest). Enforcement client-only |
| FR-06 | Should | View/update permitted profile details | 🟡 | Phase C: donor `updateDonorProfile` (name, phone, donor type; validated in state; history + audit without the phone value), NGO `updateNgoOrganizationProfile` (changed-field history; admins alerted when a pending/verified NGO changes name, official email or address; verification unchanged), admin name/phone validated. Email and account type read-only; unsaved-changes prompt; errors beside fields with input kept (Phase C, 2026-12-10, `test/phase_c_test.dart`) |
| FR-07 | Must | Admin suspends/deactivates account **with recorded reason** | 🟡 | `suspendUser/activateUser(reason:)` require a reason; audit entry + user notification; reason dialog in `admin_user_details_screen.dart` (2026-12-10, `admin_workflow_test.dart`). In-memory only |
| FR-08 | Must | Suspended/disabled/unverified accounts blocked from restricted actions | 🟡 | `_requireNotSuspended`, login gate, `ngoRequestBlockedReason` (unverified/suspended NGOs cannot request; donors cannot approve them). Client/in-memory only |
| FR-09 | Must | Clear errors without revealing account existence | 🟡 | Phase C: field-level registration errors; the duplicate-email message names no account and points to log in; login says "Incorrect email or password." for both unknown email and wrong password; unexpected failures show a generic message. Real Firebase Auth error mapping still to do (Phase C, 2026-12-10, `test/phase_c_test.dart`) |

### §5.2 Donor profile and donation management

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-10 | Must | Create listing: name, category, qty, unit, deadline, pickup availability, general area, notes | 🟡 | `donor/donation_form.dart`, `DonorState.createDonation`/`_validateListing` (field lengths, unit, window must end in future); area relabelled "General pickup area" — exact address only after approval. Client/in-memory only (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-11 | Must | Divisible vs single-lot flag | 🟡 | `DonationModel.divisible` (explicit choice in the form) now drives allocation: several approvals for divisible donations, one for single-lot (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-12 | Must | Food info: type/state, prep/packaging time, storage, ingredients/allergens, packaging condition, safety declaration | 🟡 | `models/food_info.dart`, `DonationModel.foodInfo/declarationAccepted`, form "Food details" section + declaration checkbox. Free-text values; category-specific fields wait on DEC-02; declaration wording interim pending DEC-07 (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-13 | Should | Upload photos with type/size validation | 🟡 | DEC-19: `image_picker` (gallery/camera), JPEG/PNG sniffed from bytes, ≤ 5 MB, ≤ 5 per donation (`local_attachment.dart`, `services/attachment_picker.dart`); `DonationPhotosField` in the form, `DonationPhotoStrip` on donor + NGO details, first photo on NGO browse cards; missing file → "Photo unavailable". **Files stay on the device; no Storage upload** (Phase B, 2026-12-10, `test/phase_b_test.dart`) |
| FR-14 | Must | Donor views own listings, quantities, requests, statuses | 🟡 | Details: total / open / reserved / collected / requested quantities, every approved pickup, partial-stage chip (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-15 | Must | Edit/cancel only when status and reservation permit | 🟡 | `DonorState.canEditOrCancel`: owner only, Available/Requested, and no approved allocation; quantity not below a pending request (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-16 | Must | See requests incl. NGO identity/**verification status**, qty, proposed time | 🟡 | `UserModel.verificationStatus` + `ngoVerificationLabel` shown on request cards/details; every NGO is "Not verified" until FR-20–FR-25 exist |
| FR-17 | Must | Approve/reject with rejection reason | 🟡 | `rejectRequest(reason:)` optional reason (dialog with suggestions), shown to donor and in NGO notification; approval re-checks quantity (BR-05). Not atomic/server (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-18 | Must | Confirm/update pickup window + authorized pickup instructions after approval | 🟡 | `DonorState.confirmPickup`, `donor/pickup_coordination_screen.dart`, `approved_pickup_card.dart`; stored on request as `confirmedPickupTime`/`pickupInstructions` (excluded from `toMap`) (2026-12-10, `test/donor_workflow_test.dart`) |
| FR-19 | Should | Chronological history of donation/request events | 🟡 | History now shows actor, transition and reason (`HistoryTimelineEntry`); in-memory only (2026-12-10, `test/donor_workflow_test.dart`) |

### §5.3 NGO verification and organization profile

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-20 | Must | Org profile: name, contact person, official contacts, address/area, service area, description | 🟡 | `NgoWorkflow.updateNgoOrganizationProfile` (all fields required + validated), `ngo_profile_screen.dart` edit form (Phase C: read-only sign-in email and verification status, discard prompt), completeness checklist (Phase C, 2026-12-10, `test/phase_c_test.dart`) |
| FR-21 | Must | Submit verification info/documents | 🟡 | `ngo_verification_screen.dart` uses `file_picker`; PDF/JPEG/PNG sniffed, ≤ 10 MB, ≤ 5 files; a document without a selected file is refused (`VerificationDocument.hasFile`). **Kept on the device, not uploaded to private Storage** (Phase B, 2026-12-10, `test/phase_b_test.dart`) |
| FR-22 | Must | States Draft / Pending Review / Verified / Rejected / Suspended | 🟡 | `NgoVerificationStatus` on the user record; transitions validated in `submitVerification` / `reviewNgoVerification` |
| FR-23 | Must | Admin approve/reject with reason, reviewer, timestamp | 🟡 | `reviewNgoVerification` records reviewer, time, reason; `admin/admin_verification_screens.dart` shows each file (name, type, size, date), image preview dialog, "no in-app PDF viewer" note, missing-file notice (`ngo_workflow_test.dart`, `guest_admin_ui_test.dart`, `test/phase_b_test.dart`) |
| FR-24 | Must | Live requests restricted to verified active NGOs | 🟡 | `requestPickup` → `ngoRequestBlockedReason`; `approveRequest` re-checks the requester (TC-03 equivalent in `ngo_workflow_test.dart`). Not server-enforced |
| FR-25 | Should | NGO sees status/rejection reason; resubmit | 🟡 | `NgoVerificationStatusCard`; resubmission with new files increments `submissionCount`; decision notification (Phase B, 2026-12-10, `test/phase_b_test.dart`) |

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
| FR-34 | Must | Track total, reserved, collected, remaining quantities | 🟡 | `quantitiesFor` / `remainingQuantity` from per-request allocations and recorded collected quantities. Phase A: an unrecorded (null) collected quantity is never counted as the approved amount; `unrecordedCollections` / `collectedUnknown`, shown as "Not recorded" (incl. Delivered listings with no pickup request) (2026-12-10, `test/donor_allocation_test.dart`, `test/phase_a_test.dart`) |
| FR-35 | Must | Atomic backend allocation limits | 🟡 | Checks + update in one synchronous `approveRequest` step; conflicting-approval test. Real atomicity needs a Functions transaction |
| FR-36 | Must | Divisible: multiple approvals within quantity | 🟡 | `approveRequest` allows several allocations while they fit; same NGO cannot hold two (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-37 | Must | Non-divisible: max one active approval | 🟡 | Enforced for single-lot donations only (2026-12-10, `test/donor_allocation_test.dart`) |
| FR-38 | Must | Separate donation and request statuses; validate transitions | 🟡 | DEC-12: stored §6.2/§6.3 enums, `donationTransitions` / `requestTransitions` checked by `_setDonationStatus` / `_moveRequest`; legacy values migrated in `fromMap`. Client-side only (no Cloud Functions yet) (Phase B, 2026-12-10, `test/phase_b_test.dart`) |
| FR-39 | Must | Record actor, timestamp, prev/new state, reason | 🟡 | `DonationHistoryModel.actorName/fromStatus/toStatus/reason` plus `requestFromStatus/requestToStatus` for every request transition (Phase B); field-level previous → new for `donationUpdated` (Phase A); history is append-only in memory, not immutable/server (`test/donor_workflow_test.dart`, `test/phase_a_test.dart`, `test/phase_b_test.dart`) |
| FR-40 | Must | No Delivered before Collected | 🟡 | `markRequestDelivered` checks client-side |
| FR-41 | Must | No success shown until backend confirms | 🟡 | Synchronous in-memory calls; will need async handling |

### §5.6 Pickup coordination and exception handling

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-42 | Must | Show confirmed window + authorized pickup details to both parties | 🟡 | Donor `ApprovedPickupCard`; NGO `_PickupCoordinationCard` in `ngo_request_details_screen.dart` (only after donor confirmation). Admin request view deliberately omits instructions (BR-15) |
| FR-43 | Must | NGO records collection, time, **actual quantity** | 🟡 | `ngo_collection_screen.dart` → `markRequestCollected(actualQuantity:, collectedAt:, pickupCode:)`; only from Scheduled, only by the approved NGO, once; over-collection refused (TC-14 equivalent) (`ngo_workflow_test.dart`, `test/phase_b_test.dart`) |
| FR-44 | Should | One-time pickup code (DEC-03) | 🟡 | DEC-03: 6-digit code from `Random.secure` when the pickup is scheduled, shown to the donor only, entered by the NGO; 5 wrong attempts lock it; fallback `confirmHandoverWithoutCode` (donor, reason, once). Code kept out of notifications, history and `toMap` (Phase B, 2026-12-10, `test/phase_b_test.dart`) |
| FR-45 | Must | Cancel approved pickup with reason; notify; release per rules | 🟡 | `cancelApprovedPickup` from donor and NGO screens; reason required, other party notified, allocation released. DEC-04 cut-off: not after the scheduled pickup time (unless No-show); button disabled with an explanation (Phase B, 2026-12-10, `test/phase_b_test.dart`) |
| FR-46 | Should | No-show reporting | 🟡 | `reportNoShow`: Scheduled → stored **No-show** status (DEC-12); accepting a reschedule returns it to Scheduled (`test/donor_allocation_test.dart`) |
| FR-47 | Should | Rescheduling accepted by other party | 🟡 | `proposeReschedule` / `respondToReschedule` in both Donor and NGO UIs. Phase A: declining keeps the previous confirmed time; `confirmPickup` cannot change the time while a proposal is open (`test/phase_a_test.dart`) |
| FR-48 | Must | Automatic expiry of donations/requests; release reservations | 🟡 | `processExpiry` runs on app start, on resume (`FoodLinkApp` lifecycle observer) and before every state operation. DEC-04: pending → Expired; Approved/Scheduled/No-show uncollected → Expired with a reason, quantity released, NGO + admins notified; collected allocations and disputes untouched; history kept. Client-evaluated, no scheduled job (Phase B, 2026-12-10, `test/phase_b_test.dart`) |
| FR-49 | Should | Record food rejected at collection with reason | 🟡 | `refuseAtCollection` (Scheduled → Cancelled with `collectionRejection`); listing closes as Cancelled if every allocation was refused; donor and admins notified (`ngo_workflow_test.dart`, `test/phase_b_test.dart`) |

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
| FR-60 | Should | Report donation/account/transaction issue | 🟡 | Phase C: shared `screens/issues/issue_report_screens.dart` (form with donation and pickup pickers, confirmation with reference `RPT-nnnn`, My reports, report details with status history and outcome). Donor entry points: flag action on donation and request details, Profile → My reports. State checks participation and donation ownership, drops related IDs for account reports, refuses identical resends; reports visible only to the reporter and admins (Phase C, 2026-12-10, `test/phase_c_test.dart`) |
| FR-61 | Should | Admin reviews reports, records resolution | 🟡 | `startIssueReview`, `addIssueNote`, `resolveIssue(cancelPickup:)`, `dismissIssue`. Complaint vs dispute kept separate: only a transaction report about an active pickup disputes it (`opensDispute`) and only that report can cancel the pickup (Phase C bug fix: a donation report could show "Resolve and cancel pickup" and silently do nothing). Reporter sees status changes, not internal notes (`admin_workflow_test.dart`, `guest_admin_ui_test.dart`, `test/phase_b_test.dart`, `test/phase_c_test.dart`) |
| FR-62 | Must | Admin hides/removes listings with reason + action history | 🟡 | `hideDonation`/`restoreDonation` ("Under review" flag, DEC-12 interim) and `removeDonation(reason:)`; audit + donor notification (2026-12-10, `admin_workflow_test.dart`) |
| FR-63 | Could | Ratings/reviews after completed transaction | ❌ | — |

### §5.10 Administration

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-64 | Must | View/search users, verifications, donations, requests, complaints | 🟡 | Users/Donations/Requests tabs + verification queue (name search combined with status filter, Phase A) + issue queue, each with search/filters (`test/phase_a_test.dart`) |
| FR-65 | Must | Approve/reject/suspend NGO verification with reason + audit | 🟡 | `reviewNgoVerification` (reason required for reject/suspend) + audit entry + verification history on the review screen |
| FR-66 | Must | Suspend/reactivate accounts with reason | 🟡 | Reason required for both; audited; user notified |
| FR-67 | Should | Moderate reported listings and complaints | 🟡 | Donation details list related reports with hide/remove actions; issue review flow |
| FR-68 | Must | Audit log of sensitive admin actions and important transaction changes | 🟡 | `models/audit_log_model.dart`, append-only `_auditLog` fed by every history event and admin action; admin-only `auditLog()` + `AdminAuditLogScreen`. Phase A: admin account creation and admin profile updates audited (no credentials/phone values); actors identified by stable user ID (`test/phase_a_test.dart`). **In-memory, not tamper-proof, not server-written** |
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
| NFR-12 Localization readiness | Centralized strings | 🟡 | `lib/core/strings/` (`donor_strings`, `ngo_strings`, `admin_strings`, `guest_strings`, Phase C `account_strings`, `issue_strings`); older screens and `DonorState` messages still inline |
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
| BR-09 | 🟡 | Pending does not reserve (DEC-04 confirmed); `requestPickup` no longer changes the donation status |
| BR-10 | 🟡 | Phase B: approved pickups are scheduled with a code, and every approved request ends in a recorded outcome (Collected/Delivered, Cancelled with reason, Expired at the deadline, No-show, Disputed). Client-side only |
| BR-11 | 🟡 | `markRequestDelivered` refuses an uncollected allocation (client/in-memory) |
| BR-12 | 🟡 | Collected ≤ approved and distributed ≤ collected enforced per allocation; admin correction not built |
| BR-13 | 🟡 | Reasons required for donor/NGO cancellations, admin suspension/reactivation, removal, hiding and verification rejection/suspension |
| BR-14 | 🟡 | `processExpiry` at the safe-use deadline (DEC-04 auto-close, cut-off at scheduled time); client-evaluated |
| BR-15 | 🟡 | Private pickup details only on the approved request, shown to donor (and later NGO); listings show the general area only |
| BR-16 | 🟡 | Append-only in-memory audit log; issue and verification histories kept. Not immutable/server-written |
| BR-17 | ❌ | No reviews |
| BR-18 | 🟡 | `beneficiaryCount` is an aggregate integer only; no identities stored |

TC-01…TC-24 (SRS §14) have **no automated coverage against Firebase yet**. The 350
in-memory prototype tests (`test/*.dart`, Phase C 2026-12-10) exercise client-side equivalents
of TC-02 (NGO cannot self-verify), TC-03, TC-04, TC-05, TC-06 (guest/other-party privacy),
TC-07, TC-08, TC-09/TC-10 (sequential, not concurrent), TC-11, TC-13, TC-14, TC-15,
TC-17, TC-19, TC-20, TC-22 and TC-23. None of these is a security-rules or emulator test:
TC-01, TC-16, TC-18, TC-21 and real concurrency (TC-09) need Firebase. New suites:
`ngo_workflow_test.dart`, `admin_workflow_test.dart`, `guest_admin_ui_test.dart`,
`phase_a_test.dart`, `phase_b_test.dart` (photos, documents, pickup code, expiry,
statuses, disputes; TC-12/TC-13/TC-14 equivalents), `phase_c_test.dart` (issue
reporting, profiles, registration errors, demo preview; TC-02/TC-20/TC-21
equivalents).

## 4. Status model (FR-38, SRS §6.2/§6.3) — DEC-12 implemented (Phase B)

Both enums now store exactly the SRS states. Transitions are checked against
`donationTransitions` (`lib/models/donation_model.dart`) and `requestTransitions`
(`lib/models/pickup_request_model.dart`); every change is written to history.

| Old prototype value | Migrated to (`fromMap`) |
|---|---|
| donation `requested` | Available (pending requests hold nothing, BR-09) |
| donation `delivered` | Completed |
| donation `removed` | Cancelled (`cancelledByAdmin`) |
| donation `underReview` flag | Under Review (`statusBeforeReview`) |
| request `approved` + `deliveredAt` / `collectedAt` / confirmed time + instructions | Delivered / Collected / Scheduled |
| request `cancelled` + `expiredAt` | Expired |

Donation status is recomputed from its allocations (Partially Reserved, Reserved,
Partially Collected, Collected, Completed); Draft, Under Review, Cancelled and
Expired are set by explicit actions. Remaining gap: the checks run on the client,
not in trusted Cloud Functions (P4).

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
