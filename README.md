# FoodLink – Smart Food Donation & Rescue App

**A Flutter + Firebase coordination app for surplus-food donation, pickup, collection and distribution.**

FoodLink connects **Donors**, **verified NGOs**, **Administrators**, and a signed-out **Guest** surface. Donors publish surplus-food listings, NGOs request and collect eligible food, and Administrators verify organizations, manage accounts and moderate the platform.

> **Academic demonstration scope:** FoodLink is a university semester project. The current Firebase setup is designed for the free **Spark plan**. It does not require Blaze billing, deployed Cloud Functions, a Firebase Storage bucket, or FCM push sending.

## Project Overview

FoodLink provides a role-based workflow for coordinating surplus-food donations from listing to distribution. The implementation uses Flutter for the client, Firebase Authentication for account credentials, Cloud Firestore for profiles and workflow data, and Firestore security rules for authorization and data validation.

The repository contains a working Flutter application, Firebase configuration, Firestore rules and indexes, Flutter unit/widget tests, and Firebase Emulator rules tests. The Android-first app also has generated Firebase options for Android, iOS, macOS, web, and Windows; Linux is not configured in `firebase_options.dart`.

## Project Description

The app allows a Donor to create a detailed donation with food information, quantity, pickup availability, safe-use deadline, general pickup area, divisibility, notes, and optional photos. A verified and active NGO can browse eligible listings, request a quantity and proposed pickup time, coordinate approval, confirm collection, and record distribution outcomes.

The app also provides:

- Email/password authentication and email-verification gating.
- Role-specific dashboards and navigation.
- NGO organization profiles and manual verification review.
- Donation editing, cancellation, history, and status transitions.
- Pickup request approval, rejection, scheduling, rescheduling, cancellation, and exception handling.
- A one-time pickup code with a donor fallback confirmation.
- In-app realtime notifications.
- Admin account management, NGO verification, listing moderation, issue review, reports, and audit history.
- A static Guest experience that reads no shared application data.

## Problem Statement

Surplus food and community needs often coexist, but coordination may rely on scattered calls, messages, and informal contacts. This can lead to missed pickups, duplicate requests, unclear quantities, inaccessible handling information, and limited evidence of what happened after collection.

FoodLink provides a shared, role-based workflow that records listing details, request decisions, quantities, pickup coordination, collection, distribution outcomes, and administrative review.

## Project Objectives

- Provide an accessible Flutter interface for Donors and NGOs.
- Capture useful food, quantity, deadline, storage, allergen, and pickup information.
- Restrict live requests to active, verified NGOs.
- Prevent duplicate requests and over-allocation within the implemented Firestore workflow.
- Coordinate pickup through scheduling, rescheduling, cancellation, and a one-time code.
- Record collected and distributed quantities and explicit exceptions.
- Protect exact pickup details and pickup codes with separate restricted Firestore documents.
- Give Administrators verification, moderation, account-status, issue, report, and audit capabilities.
- Use Firebase Authentication, Cloud Firestore, and Firestore rules without requiring paid Firebase services.

## Key Features

### Donor features

- Register and sign in with email/password.
- Create a draft or publish a donation.
- Add food category, quantity/unit, safe-use deadline, pickup window, general pickup area, notes, food details, and a safety declaration.
- Mark a donation as divisible or whole-lot.
- Add up to five validated JPEG/PNG photos, stored as base64 slots in Firestore.
- Edit or cancel eligible listings.
- View donation status, quantities, requests, history, and impact summaries.
- Approve or reject pickup requests.
- Confirm pickup timing and share approved pickup instructions.
- Generate a one-time pickup code and use the donor fallback handover confirmation.
- Receive in-app notifications and review notification history.
- Update profile details and donor type.

### NGO features

- Create and edit an organization profile.
- Submit or resubmit NGO verification information and locally selected documents.
- Browse eligible donations with category, deadline, area, quantity, and pickup availability filters.
- Request a quantity and proposed pickup time.
- View pending, approved, scheduled, collected, delivered, cancelled, expired, no-show, and disputed requests.
- Cancel pending requests and propose or answer rescheduling.
- Record collection using the pickup code or donor fallback.
- Record refused food at collection with a reason.
- Record distributed quantity, remaining quantity, an exception reason, and aggregate beneficiary count.
- View collection history, impact, notifications, and issue reports.

### Admin features

- Review pending NGO verification submissions.
- Approve, reject, suspend, or restore NGO verification status.
- Suspend or reactivate other accounts.
- Search and inspect users.
- View all donations and pickup requests.
- Hide, restore, or remove listings with reasons.
- Review and resolve or dismiss issue reports and disputes.
- View platform reports and audit history.
- Manage configurable donor-type categories.

> Administrators are monitoring/moderation roles in the implemented workflow. The rules do not allow an Admin to approve/reject pickup requests, mark collection, or record distribution.

### Guest features

- View the FoodLink introduction and “How it works” content.
- Read general food-safety guidance and the platform disclaimer.
- Choose to register as a Donor or NGO or sign in.
- Access no shared donation, request, profile, or verification data.

## User Roles and Responsibilities

| Role | Responsibilities and implemented access |
|---|---|
| **Donor** | Publishes and manages own donations; reviews requests for own listings; approves/rejects; coordinates pickup; confirms handover; views history and notifications. |
| **NGO** | Completes organization profile; submits verification; browses eligible listings; requests pickup; coordinates collection; records collection/distribution; reports issues. |
| **Admin** | Provisioned out-of-band; verifies NGOs; manages account status; moderates listings; reviews issues/disputes; monitors workflow, reports, and audit history. |
| **Guest** | Signed-out static information and registration/sign-in entry points only. |

## Application Workflow

1. A Donor or NGO registers with email/password. Firebase Authentication stores credentials, while a `users/{uid}` Firestore document stores the role and account fields.
2. The user verifies their email. The auth gate does not show a dashboard until email verification succeeds.
3. A Donor creates a donation, optionally saves it as a draft, or publishes it with validated food, quantity, deadline, pickup, and photo information.
4. An active, verified NGO browses eligible listings and submits a pickup request with a quantity and proposed pickup time.
5. A pending request does not reserve quantity. The Donor approves or rejects it. Approval reserves the requested quantity and updates the relevant allocation/counter documents.
6. The Donor confirms the pickup schedule and may reschedule or cancel with a reason. The pickup code is generated for the scheduled handover.
7. The NGO confirms collection with the one-time code or asks the Donor to use the in-app fallback. The actual collected quantity and handover method are recorded.
8. The NGO records distribution, remaining quantity, exception details, and aggregate beneficiary count when applicable.
9. The app writes workflow history, audit entries, and in-app notifications. Admins can review verification, moderation, issues, reports, and platform activity.

## Technologies and Tools Used

| Area | Technology |
|---|---|
| Client framework | Flutter and Dart |
| State management | `ChangeNotifier` with a shared `DonorState` singleton |
| Authentication | Firebase Authentication email/password |
| Database | Cloud Firestore |
| Authorization | Firestore security rules with document-based roles |
| File selection | `image_picker` and `file_picker` |
| UI | Material Design, custom Warm Rescue theme and role components |
| Testing | `flutter_test`, fake Firebase packages, Firebase Emulator Suite |
| Rules test runtime | Node.js and Java |
| Firebase CLI | Firebase CLI for rules/index deployment and emulator tests |

The dependency versions are declared in [`pubspec.yaml`](pubspec.yaml). Core runtime dependencies include `firebase_core`, `firebase_auth`, `cloud_firestore`, `image_picker`, `file_picker`, and `flutter_web_plugins`.

## System Architecture

The current application uses a presentation → state → repository → Firebase flow:

```text
Flutter screens/widgets
        ↓
DonorState + account/NGO/admin workflow parts
        ↓
Auth, profile, donation, image, and pickup repositories
        ↓
Firebase Authentication / Cloud Firestore
        ↓
Firestore security rules and indexes
```

### Main project structure

| Path | Purpose |
|---|---|
| [`lib/main.dart`](lib/main.dart) | Initializes Firebase and starts the app. |
| [`lib/app.dart`](lib/app.dart) | Root theme, auth gate, lifecycle, and expiry sweep. |
| [`lib/firebase_options.dart`](lib/firebase_options.dart) | Generated Firebase options for configured platforms. |
| [`lib/screens/`](lib/screens/) | Authentication, Guest, Donor, NGO, Admin, issue, and shared screens. |
| [`lib/state/`](lib/state/) | Shared `ChangeNotifier`, account workflow, NGO workflow, and Admin workflow. |
| [`lib/repositories/`](lib/repositories/) | Interfaces and Firebase/in-memory implementations. |
| [`lib/models/`](lib/models/) | Domain models for users, donations, requests, verification, notifications, history, and issues. |
| [`lib/widgets/`](lib/widgets/) | Shared and role-specific UI components. |
| [`lib/core/`](lib/core/) | Theme, strings, validators, and formatting utilities. |
| [`test/`](test/) | Flutter unit and widget tests. |
| [`tests/rules/`](tests/rules/) | Firestore and optional Storage rules tests. |
| [`docs/`](docs/) | SRS, architecture, Firebase, requirements, testing, and decision documents. |
| [`functions/`](functions/) | Optional future TypeScript Cloud Functions source; not deployed for the Spark demo. |

## Firebase Integration

### Current Spark-plan implementation

- Firebase Authentication provides email/password credentials and email-verification state.
- Cloud Firestore stores profiles, donations, pickup workflow data, notifications, history, audit records, and images as base64.
- `users/{uid}.role` is the role source of truth. The app does not use custom claims.
- Admin accounts are provisioned manually in the Firebase Console; no client path creates or promotes an Admin.
- Firestore rules enforce account status, verified email, role, ownership, NGO verification, state transitions, quantity counters, privacy, and append-only audit behavior.
- Donation photos are stored as base64 slots in `donationImages/{donationId}` because a Firebase Storage bucket requires Blaze.
- Notifications are durable in-app Firestore records. FCM push sending is not implemented or deployed.
- Expiry is handled by client sweeps plus deadline checks in Firestore rules. There is no deployed scheduled function.

### Important Firestore collections

| Collection/document | Purpose |
|---|---|
| `users/{uid}` | Account role, status, profile fields, donor type, and timestamps. |
| `ngoProfiles/{uid}` | Organization profile and NGO verification status. |
| `appConfig/donorTypes` | Admin-managed donor-type categories. |
| `donations/{id}` | Public donation listing and quantity/status fields. |
| `donationPrivate/{id}` | Exact pickup address, instructions, and private donor details. |
| `donationImages/{id}` | Up to five base64 image slots and metadata. |
| `pickupRequests/{id}` | Pickup request status, quantities, proposed time, and workflow fields. |
| `activePickupRequests/{donationId_ngouid}` | Active duplicate-request lock. |
| `allocations/{requestId}` | Approved allocation quantities and status. |
| `pickupRequestPrivate/{id}` | Pickup code and private handover fields. |
| `pickupCodeAttempts/{id}` | NGO pickup-code attempts. |
| `pickupEvents/{id}` | Append-only pickup event history. |
| `notifications/{id}` | Realtime in-app notifications. |
| `distributionRecords/{id}` | Distribution outcome and exception details. |
| `auditLogs/{id}` | Admin append-only audit entries. |

The rules and indexes are maintained in [`firestore.rules`](firestore.rules) and [`firestore.indexes.json`](firestore.indexes.json). The configured composite index is `donations(status ASC, safeUseDeadline ASC)`.

## Screenshots

The repository contains one valid existing project screenshot:

![Donor pickup requests screen](flutter_02.png)

*Existing screenshot of the Donor pickup requests view. `flutter_01.png` is present in the repository but is a zero-byte file and is not used.*

## Prerequisites

- Flutter SDK that provides Dart `>=3.13.4 <4.0.0`.
- Android Studio/Android SDK and an Android device/emulator for the primary target.
- Firebase project access for the demo project or your own Firebase project.
- Firebase CLI for deploying rules/indexes and running emulator tests.
- Node.js 20 or newer and Java 17 or newer for the rules test suite.
- Internet access for package restoration and Firebase setup.

Run `flutter doctor -v` before setup to identify missing Flutter or platform tooling.


## Firebase Configuration

The repository already contains generated Firebase configuration:

- Demo project ID: `foodlink-donor-app-2026`
- Development project ID: `foodlink-donor-app-dev-2026`
- Emulator Suite project ID: `demo-foodlink`
- Firestore location for the demo: `asia-south1`

The project aliases are defined in [`.firebaserc`](.firebaserc), but the repository's default alias points to the development project. Always pass `--project` explicitly when deploying.

### Demo project setup

1. In Firebase Console, enable **Email/Password** authentication.
2. Create a Firestore database in `asia-south1` using production mode.
3. Deploy the repository rules and indexes:

   ```powershell
   firebase login
   firebase deploy --only firestore --project foodlink-donor-app-2026
   ```

4. Provision the first Admin account manually using [`docs/firebase/admin-provisioning.md`](docs/firebase/admin-provisioning.md). No client path creates an Admin.
5. Verify the app with fresh Donor and NGO accounts, and confirm the Admin dashboard opens after the Admin document is created and the Admin email is verified.

Do not deploy `functions` or `storage` for the academic demo. `functions/` and `storage.rules` are optional future paths.

### Using a different Firebase project

The existing [`lib/firebase_options.dart`](lib/firebase_options.dart) and [`android/app/google-services.json`](android/app/google-services.json) target `foodlink-donor-app-2026`. If you intentionally use another project, regenerate platform configuration with FlutterFire CLI and review every changed file before committing it.

## How to Run

```powershell
flutter pub get
flutter run
```

For a specific device:

```powershell
flutter devices
flutter run -d <device-id>
```

The app initializes Firebase in `main()` before constructing the UI. If Firebase initialization fails, confirm that the selected platform has valid generated configuration and that the Firebase project is reachable.

## Testing and Code Quality

### Flutter analysis and tests

```powershell
flutter analyze
flutter test
```

The test suite includes authentication, role routing, donor workflows, NGO workflows, Admin workflows, Firestore repositories, storage/image behavior, Firebase initialization, and widget/integration scenarios.

### Firestore rules tests

The rules tests run only against the local Firebase Emulator Suite with the fake project ID `demo-foodlink`.

The full suite includes optional `storage.rules` tests. Storage rules are not deployed for the Spark demo; donation photos use base64 Firestore documents.

## Project Limitations and Academic Scope

- This is an academic demonstration, not a commercial or public production service.
- Firebase remains on the free Spark plan; no Blaze billing or paid resources are required.
- Cloud Functions are not deployed.
- Firebase Storage is not used. Photos are base64 in Firestore with per-image and total limits.
- FCM push sending is not deployed. Notifications are in-app realtime Firestore records.
- Scheduled expiry is not deployed. The app sweeps expiry on startup/resume and workflow operations, while rules reject late protected writes.
- Admin and audit operations are client-written under rules. The optional Functions path would provide stronger server-side guarantees.
- NGO verification documents are selected and validated locally; the current Spark demo does not upload them to Firebase Storage.
- Spark quotas and the lack of backups/PITR make demo data disposable.
- The exact pilot city/area, category-specific form rules, and local food-handling/legal guidance remain pending project decisions.
- Linux Firebase options are not configured.
- The repository has no license file.

## Future Enhancements

The following items are planned possibilities, not implemented deployment features:

- Deploy trusted Cloud Functions for sensitive transitions, atomic allocation, scheduled expiry, and server-written audit records.
- Add Firebase Storage and image rules if the project moves to Blaze.
- Add FCM push delivery and device-token lifecycle handling.
- Add App Check and stronger production hardening.
- Add backup/PITR and production data retention policies.
- Add pagination and offline-first synchronization for larger datasets.
- Confirm the pilot area and category-specific food requirements.
- Add localization and broader platform configuration.
- Expand reporting and impact analytics.

## Team Members

Verified from the project SRS:

| Name | SAP ID |
|---|---|
| Iqtedar Hassan | 64280 |
| M. Adeel | 64010 |

The repository does not verify GitHub usernames or individual source-file ownership, so no additional contributor identities are listed.
