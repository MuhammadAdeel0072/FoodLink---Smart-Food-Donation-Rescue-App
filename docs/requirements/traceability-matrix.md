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
| FR-04 | Must | Role assigned/enforced by trusted server data; no self-assign Admin | 🟡 | `register()` refuses Admin; role chosen client-side; no server |
| FR-05 | Must | Role-specific navigation and dashboards | 🟡 | `lib/screens/dashboard_screen.dart`, `lib/widgets/role_nav_shell.dart`; UI complete, enforcement client-only |
| FR-06 | Should | View/update permitted profile details | 🟡 | `donor/edit_profile_screen.dart`, `ngo/ngo_profile_screen.dart`, `admin/admin_profile_screen.dart` |
| FR-07 | Must | Admin suspends/deactivates account **with recorded reason** | 🟡 | `DonorState.suspendUser/activateUser`; **no reason captured** |
| FR-08 | Must | Suspended/disabled/unverified accounts blocked from restricted actions | 🟡 | `_requireNotSuspended`, login gate; no "unverified" concept |
| FR-09 | Must | Clear errors without revealing account existence | 🟡 | Needs review once Firebase Auth error mapping exists |

### §5.2 Donor profile and donation management

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-10 | Must | Create listing: name, category, qty, unit, deadline, pickup availability, general area, notes | 🟡 | `donor/donation_form.dart`, `DonorState.createDonation`, `DonationModel` |
| FR-11 | Must | Divisible vs single-lot flag | ❌ | No `divisible` field |
| FR-12 | Must | Food info: type/state, prep/packaging time, storage, ingredients/allergens, packaging condition, safety declaration | ❌ | Only a free-text notes hint mentions allergens/packaging |
| FR-13 | Should | Upload photos with type/size validation | ❌ | No image support |
| FR-14 | Must | Donor views own listings, quantities, requests, statuses | 🟡 | `donor/my_donations_screen.dart`, `donation_details_screen.dart` (no reserved/remaining qty) |
| FR-15 | Must | Edit/cancel only when status and reservation permit | 🟡 | `DonationStatus.isEditable`, `edit_donation_screen.dart`, `cancelDonation` (no cancellation reason, BR-13) |
| FR-16 | Must | See requests incl. NGO identity/**verification status**, qty, proposed time | 🟡 | `donor/pickup_requests_screen.dart`, `request_details_screen.dart`; no verification indicator |
| FR-17 | Must | Approve/reject with rejection reason | 🟡 | `approveRequest/rejectRequest`; **no rejection reason**; not atomic/server |
| FR-18 | Must | Confirm/update pickup window + authorized pickup instructions after approval | ❌ | No private pickup details or scheduling |
| FR-19 | Should | Chronological history of donation/request events | 🟡 | `donation_history_model.dart`, `donor/donation_history_screen.dart` (in-memory, no actor/prev/new state) |

### §5.3 NGO verification and organization profile

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-20 | Must | Org profile: name, contact person, official contacts, address/area, service area, description | 🟡 | `UserModel.ngoDescription/workingArea/communitiesServed`; missing contact person, official email, address |
| FR-21 | Must | Submit verification info/documents | ❌ | — |
| FR-22 | Must | States Draft / Pending Review / Verified / Rejected / Suspended | ❌ | — |
| FR-23 | Must | Admin approve/reject with reason, reviewer, timestamp | ❌ | — |
| FR-24 | Must | Live requests restricted to verified active NGOs | ❌ | `requestPickup` checks role + not suspended only |
| FR-25 | Should | NGO sees status/rejection reason; resubmit | ❌ | — |

### §5.4 NGO discovery and pickup requests

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-26 | Must | Verified NGO browses eligible listings without private contacts/addresses | 🟡 | `ngo/ngo_browse_donations_screen.dart`, `DonorState.ngoAvailableDonations`; no verification gate; model has no private address at all |
| FR-27 | Must | Filter by category, deadline, area, **quantity, pickup availability** | 🟡 | Category, area and deadline filters exist; quantity/availability filters missing |
| FR-28 | Must | Earliest safe-use deadline first, shown clearly | 🟡 | Sorted by deadline; `DeadlinePill`/`DeadlineRing` |
| FR-29 | Must | Details for suitability: food info, qty, storage, photos, window | 🟡 | `ngo/ngo_donation_details_screen.dart`; food info/photos missing (FR-12/13) |
| FR-30 | Must | Request with quantity + proposed pickup time | 🟡 | `ngo/ngo_request_pickup_screen.dart`, `DonorState.requestPickup` |
| FR-31 | Must | Reject unavailable/expired/cancelled/insufficient requests | 🟡 | Client-side checks in `requestPickup` |
| FR-32 | Must | NGO views own requests, cancels pending **with reason** | 🟡 | `ngo/ngo_my_requests_screen.dart`, `cancelPickupRequest` (no reason) |
| FR-33 | Should | Reschedule request requiring donor confirmation | ❌ | — |

### §5.5 Reservation, quantity allocation and status management

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-34 | Must | Track total, reserved, collected, remaining quantities | ❌ | Single `quantity` field |
| FR-35 | Must | Atomic backend allocation limits | ❌ | In-memory, single-threaded only |
| FR-36 | Must | Divisible: multiple approvals within quantity | ❌ | Approval reserves whole donation |
| FR-37 | Must | Non-divisible: max one active approval | 🟡 | `approveRequest` allows only one approval per donation (for all donations) |
| FR-38 | Must | Separate donation and request statuses; validate transitions | ⚠️ | Separate enums exist, but neither matches §6.2/§6.3 (see §4) |
| FR-39 | Must | Record actor, timestamp, prev/new state, reason | ❌ | History has description + timestamp only |
| FR-40 | Must | No Delivered before Collected | 🟡 | `markRequestDelivered` checks client-side |
| FR-41 | Must | No success shown until backend confirms | 🟡 | Synchronous in-memory calls; will need async handling |

### §5.6 Pickup coordination and exception handling

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-42 | Must | Show confirmed window + authorized pickup details to both parties | ❌ | — |
| FR-43 | Must | NGO records collection, time, **actual quantity** | 🟡 | `markRequestCollected(requestId)`; no quantity/time capture |
| FR-44 | Should | One-time pickup code (DEC-03) | ❌ | — |
| FR-45 | Must | Cancel approved pickup with reason; notify; release per rules | ❌ | — |
| FR-46 | Should | No-show reporting | ❌ | — |
| FR-47 | Should | Rescheduling accepted by other party | ❌ | — |
| FR-48 | Must | Automatic expiry of donations/requests; release reservations | 🟡 | `isExpired` computed on read; no scheduled job, no stored Expired status |
| FR-49 | Should | Record food rejected at collection with reason | ❌ | — |

### §5.7 Distribution and impact records

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-50 | Must | Record distribution completion + quantity distributed | 🟡 | `markRequestDelivered`; no quantity |
| FR-51 | Must | Remaining quantity + exception reason | ❌ | — |
| FR-52 | Should | Distribution date + aggregate beneficiary count | ❌ | — |
| FR-53 | Must | History of completed/cancelled/expired/disputed per participant | 🟡 | `donor/donation_history_screen.dart`, `ngo/ngo_history_screen.dart`; no expired/disputed |
| FR-54 | Should | Admin aggregate measures (listed/collected/distributed qty, expired/cancelled) | 🟡 | `admin_dashboard.dart` counts by status; no quantity aggregates |

### §5.8 Notifications

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-55 | Must | In-app notifications for key events | ❌ | — |
| FR-56 | Should | FCM push | ❌ | — |
| FR-57 | Must | View + mark read | ❌ | — |
| FR-58 | Must | Notification failure does not corrupt transactions | ❌ | Design rule for Functions |
| FR-59 | Must | No private address/verification data in notification text | ❌ | Design rule |

### §5.9 Complaints, moderation and reputation

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-60 | Should | Report donation/account/transaction issue | ❌ | — |
| FR-61 | Should | Admin reviews reports, records resolution | ❌ | — |
| FR-62 | Must | Admin hides/removes listings with reason + action history | 🟡 | `DonorState.removeDonation` (soft remove + history); **no reason**; no "Under Review" hide |
| FR-63 | Could | Ratings/reviews after completed transaction | ❌ | — |

### §5.10 Administration

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-64 | Must | View/search users, verifications, donations, requests, complaints | 🟡 | `admin/admin_users_screen.dart`, `admin_donations_screen.dart`, `admin_requests_screen.dart`; no verifications/complaints |
| FR-65 | Must | Approve/reject/suspend NGO verification with reason + audit | ❌ | — |
| FR-66 | Must | Suspend/reactivate accounts with reason | 🟡 | `suspendUser/activateUser`; no reason/audit |
| FR-67 | Should | Moderate reported listings and complaints | ❌ | — |
| FR-68 | Must | Audit log of sensitive admin actions and transaction changes | ❌ | — |
| FR-69 | Should | Operational dashboard + impact summary | 🟡 | `admin_dashboard.dart` (16 status counters) |

### §5.11 Guest and general information

| ID | Pri | Requirement (short) | Status | Evidence / notes |
|---|---|---|---|---|
| FR-70 | Should | Welcome/about explaining purpose and process | 🟡 | `welcome_screen.dart`; `ngo/ngo_about_screen.dart` is NGO-only |
| FR-71 | Must | General food-safety guidance + "does not certify food as safe" | 🟡 | `FoodSafetyNote` (donor), `FoodSafetyCard` (NGO); confirm wording on all listing surfaces and the guest view |
| FR-72 | Must | Guests directed to register/login before private info/actions | 🟡 | No guest browsing exists; must be enforced by rules after Firebase |

## 2. Non-functional requirements

| ID | Requirement | Status | Notes |
|---|---|---|---|
| NFR-01 Usability | Consistent nav, labels, status text, destructive confirmation | 🟡 | `RoleNavShell`, `showConfirmDialog`, status chips with labels; usability walkthrough not done |
| NFR-02 Security | Firebase Auth + Rules + trusted functions | ❌ | No Firebase |
| NFR-03 Privacy | Private address/contacts/verification files restricted | ❌ | No private data model yet |
| NFR-04 Data integrity | Server-validated quantities/ownership/transitions | ❌ | Client-side only |
| NFR-05 Performance | Responsive; paginate large lists | ❌ | No pagination; no baseline |
| NFR-06 Reliability | Clear errors; no unconfirmed success | 🟡 | `showDonorSnack` errors; no network layer |
| NFR-07 Compatibility | Android emulator + a physical device | ❌ | No recorded evidence |
| NFR-08 Maintainability | UI / state / Firebase / validation / workflows separated | 🟡 | Repos + state separated; `DonorState` is a 1.2k-line god object |
| NFR-09 Validation | Client **and** backend validation | 🟡 | `core/utils/validators.dart` + state checks; no backend |
| NFR-10 Auditability | Actor, timestamp, action, record ref | ❌ | — |
| NFR-11 Accessibility | Contrast, targets, scalable text, labels | 🟡 | Tokens documented as WCAG AA; no formal review |
| NFR-12 Localization readiness | Centralized strings | ❌ | Strings inline in widgets |
| NFR-13 Backup/recovery | Documented Firebase export/restore | ❌ | Depends on DEC-05 |
| NFR-14 Data retention | Retention/deletion rules | ❌ | Not defined (DEC-15) |
| NFR-15 Documentation | Setup, Firebase config, data model, rules, deploy, tests | 🟡 | `docs/` structure created 2026-12-10; `README.md` outdated |

## 3. Business rules and acceptance tests

| BR | Status | Notes |
|---|---|---|
| BR-01 | 🟡 | Client validation in `createDonation`; "future pickup window" check to verify |
| BR-02 | 🟡 | `isEligible` filter (client) |
| BR-03 | 🟡 | Safety notes present; wording to verify |
| BR-04 | ❌ | No verification concept |
| BR-05 | 🟡 | `requestPickup` checks 0 < q ≤ quantity |
| BR-06 | ❌ | No divisibility |
| BR-07 | 🟡 | One approval per donation (applied to all donations) |
| BR-08 | ❌ | Needs Cloud Functions transactions |
| BR-09 | 🟡 | Pending does not reserve (matches MVP default; DEC-04 to confirm) |
| BR-10 | ❌ | No scheduling or final-outcome enforcement |
| BR-11 | 🟡 | Client check |
| BR-12 | ❌ | No quantities recorded |
| BR-13 | ❌ | No reasons captured |
| BR-14 | 🟡 | Read-time expiry only |
| BR-15 | ❌ | No private details model |
| BR-16 | ❌ | Mutable in-memory history only |
| BR-17 | ❌ | No reviews |
| BR-18 | ❌ | No distribution records |

TC-01…TC-24 (SRS §14) have **no automated coverage against Firebase yet**. The existing
130 prototype tests (`test/*.dart`) partly exercise the client-side equivalents of
TC-04, TC-05, TC-07, TC-08, TC-10, TC-13, TC-17 (in-memory) and TC-22. Map new tests to
TC IDs as they are written (see `docs/testing/testing-strategy.md`).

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
| Under Review | — (`removed` is the closest admin state, but it means removal, not a temporary hide) |
| (not in SRS) | `requested`: UI state "has pending requests" |

| SRS v2.0 request status | Current |
|---|---|
| Pending / Approved / Rejected / Cancelled | `PickupRequestStatus` ✔ |
| Scheduled, Collected, Delivered, Expired, No-show, Disputed | missing; Collected/Delivered derived from donation via `NgoRequestStage` |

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
