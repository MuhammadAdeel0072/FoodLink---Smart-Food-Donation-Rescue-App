---
name: firebase-architecture
description: Defines the Firebase architecture, integration standards, data modelling, backend workflows, security boundaries, and emulator-based development practices for FoodLink. Use when planning, reviewing, or implementing Firebase Authentication, Cloud Firestore, Cloud Functions, Firebase Storage, FCM, App Check, security rules, repositories, or Firebase Emulator Suite workflows.
---

# Firebase Architecture — FoodLink

**Primary architecture plan:** `docs/firebase/firebase-implementation-plan.md`  
**Security companion skill:** `firebase-security`  
**Requirements source:** FoodLink SRS v2.0  
**Project scope:** University semester project / academic demonstration.

This skill defines the architectural standards for all Firebase-related work in FoodLink. All Firebase implementations must follow the approved SRS, decision register, security requirements, and current project architecture.

The objective is to maintain a secure, modular, testable, scalable, and maintainable Firebase integration without introducing unnecessary complexity.

---

## 0. Mandatory Safety and Development Rules

These rules take priority over implementation convenience.

### Development environment

- Develop and test Firebase features against the Firebase Emulator Suite only.
- Use the fictional project ID `demo-foodlink` for emulator testing.
- Never connect development or test code to a real Firebase project.
- Never use production data for development or testing.
- Use clearly fictional seed data and test accounts.
- Keep Firebase configuration and environment-specific settings separate.

### Explicit approval required

Never perform any of the following without explicit user approval in the current conversation:

- `firebase deploy`
- `firebase use` with a real project
- `firebase projects:create`
- Firestore deletion or destructive database operations.
- Authentication import/export against a real project.
- Changes to production IAM permissions.
- Billing plan changes or enabling paid services.
- Production Storage, Functions, or FCM deployment.
- Any operation that modifies real project data or infrastructure.

Approval for one operation does not authorize unrelated operations.

### Credentials and secrets

- Never place service-account credentials or Admin SDK private keys inside Flutter code.
- Never commit private keys, passwords, access tokens, or secrets.
- Never expose sensitive credentials in logs or error messages.
- Use environment variables or secure server-side configuration where appropriate.
- Review `.gitignore` before introducing configuration files containing secrets.

### Architecture decisions

Firebase project IDs, environments, and billing decisions are governed by DEC-05.

Function language, region, and runtime are governed by DEC-09.

FlutterFire configuration and generated output are governed by DEC-13.

Do not silently change pending decisions. Identify the relevant decision and request clarification when necessary.

---

## 1. Firebase Service Responsibilities

Each Firebase service must have a clearly defined responsibility.

| Service | Responsibility | Architectural restrictions |
|---|---|---|
| Firebase Authentication | Identity, email verification, password reset, authentication lifecycle. | Authentication alone must not determine application authorization. |
| Cloud Firestore | Application records, profiles, donations, pickup requests, notifications, and workflow history. | Clients must not directly control privileged roles, verification decisions, or sensitive workflow transitions. |
| Cloud Functions | Trusted backend operations, validation, sensitive transitions, scheduled jobs, and administrative operations. | Never trust client-provided roles, quantities, ownership, or workflow states. |
| Firebase Storage | Donation photos and private NGO verification documents. | Private documents must never be exposed through unrestricted public URLs. |
| Firebase Cloud Messaging | Best-effort push notification delivery. | Push notifications must never become the source of truth. |
| Firebase App Check | Application attestation for supported Firebase services. | App Check supplements authentication, authorization, and security rules; it does not replace them. |

### Important architectural distinction

The approved future architecture may use trusted backend services for sensitive operations.

However, the currently implemented Spark-plan academic version must remain accurately documented.

Do not describe optional or planned Firebase services as deployed or operational.

---

## 2. Firestore Data Architecture

Follow the data model defined in SRS §9 and the approved implementation plan.

### Core collections

| Collection | Responsibility |
|---|---|
| `users/{uid}` | User identity reference, role, account status, and profile information. |
| `ngoProfiles/{uid}` | NGO organization profile and verification summary. |
| `ngoVerifications/{id}` | Private NGO verification submissions and documents metadata. |
| `donations/{id}` | Public donation information and eligible listing fields. |
| `donationPrivate/{id}` | Restricted pickup address and confidential donor instructions. |
| `donationImages/{id}` | Donation image metadata and references. |
| `pickupRequests/{id}` | NGO pickup requests and request lifecycle information. |
| `allocations/{id}` | Approved donation quantity allocations. |
| `pickupEvents/{id}` | Append-only collection and handover history. |
| `distributionRecords/{id}` | Distribution quantities, remaining food, and outcome information. |
| `notifications/{id}` | Persistent in-app notification records. |
| `deviceTokens/{id}` | FCM device-token registration and lifecycle information. |
| `complaints/{id}` | Complaints, disputes, and issue reports. |
| `reviews/{id}` | Reviews and feedback, if enabled by approved requirements. |
| `auditLogs/{id}` | Administrative and sensitive operation audit history. |

The final collection names and document structures must be checked against the actual implementation before introducing changes.

### Data modelling principles

1. Use Firebase Authentication UID as the primary user identity reference.
2. Use server timestamps for trusted creation and modification times.
3. Use server-generated IDs for critical backend records.
4. Perform quantity allocation and related counter updates inside Firestore transactions.
5. Keep public listing information separate from confidential pickup information.
6. Never duplicate private information into publicly readable documents.
7. Use explicit document ownership and role-based authorization.
8. Maintain append-only behavior for important workflow and audit events.
9. Define composite indexes in `firestore.indexes.json` for supported query combinations.
10. Paginate potentially large listing and history queries.
11. Validate all required fields, data types, ranges, and document relationships.
12. Avoid unnecessary denormalization and duplicated sources of truth.

### Quantity integrity

Donation quantity must remain consistent throughout the workflow.

- Pending requests must not reserve donation quantity.
- Approval must validate the currently available quantity.
- Approved allocations must not exceed the remaining available quantity.
- Collection must record the actual collected quantity.
- Distribution must account for distributed and remaining quantities.
- Concurrent requests must not produce over-allocation.

Use trusted transactions for sensitive quantity operations in the approved backend architecture.

---

## 3. Cloud Functions Architecture

Cloud Functions are intended for trusted backend operations in the future architecture.

They are not required or deployed in the current Spark-plan academic implementation.

### Standard callable function workflow

Every callable function must follow this sequence:

1. **Authentication:** Verify `context.auth` exists.
2. **App Check:** Enforce App Check where configured and supported.
3. **Account validation:** Load the user's account document and verify role, active status, and email verification where required.
4. **Input validation:** Validate the request schema, types, ranges, lengths, and allowed fields.
5. **Ownership validation:** Confirm that the caller has permission to perform the requested operation.
6. **Idempotency:** Validate or record a request key to prevent duplicate execution.
7. **Transaction:** Re-read all relevant documents and validate the current workflow state.
8. **State transition:** Apply only an explicitly permitted transition.
9. **Quantity integrity:** Update allocations and counters atomically.
10. **Audit history:** Record the sensitive operation and its outcome.
11. **Notifications:** Create persistent notification records after successful commit.
12. **Push delivery:** Attempt FCM delivery separately so notification failure cannot reverse a successful business operation.
13. **Response:** Return the minimum information required by the client.
14. **Error handling:** Map failures to appropriate `HttpsError` codes without exposing internal details.

### Planned backend operations

| Function | Responsibility |
|---|---|
| `createDonation` | Validate and create a donation. |
| `submitPickupRequest` | Submit an NGO pickup request. |
| `decidePickupRequest` | Approve or reject a request. |
| `reschedulePickup` | Request a pickup schedule change. |
| `respondToReschedule` | Accept or reject rescheduling. |
| `cancelRequest` | Cancel an eligible pickup request. |
| `confirmCollection` | Validate handover and record collection. |
| `recordDistribution` | Record distribution outcomes. |
| `expireDonations` | Process expired donations through scheduled execution. |
| `submitNGOVerification` | Submit NGO verification information. |
| `reviewNGOVerification` | Process administrative verification decisions. |
| `createNotification` | Create internal notification records. |
| `moderateComplaint` | Handle complaint moderation. |
| `getAdminOverview` | Return authorized administrative overview data. |

These names represent the planned backend interface, not confirmation that every function exists.

### State machine requirements

Request and donation transitions must match:

- SRS §6.2 — Pickup request lifecycle.
- SRS §6.3 — Donation lifecycle.

Maintain explicit transition tables in the backend implementation.

For every transition, define:

- Current state.
- Requested next state.
- Authorized actor.
- Required conditions.
- Permitted side effects.
- Quantity changes.
- Audit requirements.
- Notification requirements.

Write unit and emulator tests for every allowed and forbidden transition.

Never introduce undocumented status values or bypass established state transitions.

---

## 4. Flutter and Firebase Integration

### Dependency management

Add Firebase dependencies only when the corresponding implementation phase is approved.

Potential packages include:

| Package | Purpose |
|---|---|
| `firebase_core` | Firebase initialization. |
| `firebase_auth` | Authentication. |
| `cloud_firestore` | Firestore database operations. |
| `firebase_storage` | Image and document storage. |
| `cloud_functions` | Callable and backend function integration. |
| `firebase_messaging` | Push notifications. |
| `firebase_app_check` | App Check integration. |

Do not add all packages simply because they appear in this architecture document.

Before adding a dependency:

1. Confirm the feature is in scope.
2. Check whether an existing package already provides the required functionality.
3. Verify package compatibility with the project's Flutter and Dart SDK versions.
4. Explain why the dependency is required.
5. Add only the necessary packages.

### Repository architecture

Flutter UI components must not contain direct Firebase business logic.

Use the established architecture:

```text
Flutter Screens and Widgets
          |
          v
State Management
          |
          v
Repository Interfaces
          |
          v
Firebase Repository Implementations
          |
          v
Firebase SDK / Emulator Suite
```

Responsibilities:

- **Screens and widgets:** UI presentation and user interaction.
- **State management:** Application state, loading, success, and failure.
- **Repositories:** Data access and Firebase communication.
- **Models:** Typed application entities and serialization.
- **Security rules:** Server-enforced access restrictions.
- **Cloud Functions:** Trusted backend operations where implemented.

Follow the existing FoodLink architecture rather than introducing a new state-management framework or unnecessary abstraction.

### Error handling

- Convert Firebase exceptions into meaningful application-level failures.
- Avoid exposing raw Firebase error messages to end users.
- Provide appropriate loading, empty, success, and error states.
- Handle network interruptions and permission failures.
- Prevent duplicate submissions during pending operations.
- Dispose of listeners and subscriptions correctly.
- Avoid unnecessary Firestore reads and writes.

---

## 5. Emulator Suite Configuration

The Firebase Emulator Suite is the mandatory environment for development and testing.

### Target emulators

Configure the required services in `firebase.json`:

- Authentication.
- Firestore.
- Storage.
- Functions.
- Emulator UI.

Only enable services required by the active implementation phase.

### Flutter emulator integration

Use the appropriate emulator connection methods:

- `useAuthEmulator`
- `useFirestoreEmulator`
- `useStorageEmulator`
- `useFunctionsEmulator`

Use a compile-time configuration flag or equivalent explicit environment configuration.

Requirements:

- Test builds must never connect to real Firebase projects.
- Development builds must use the approved emulator configuration.
- Production configuration, if introduced later, must be separate and explicitly approved.
- Never rely on a default configuration that could silently connect tests to a real project.

### Start the emulators

```bash
firebase emulators:start --project demo-foodlink
```

### Execute emulator tests

From the relevant Functions or rules-test directory:

```bash
firebase emulators:exec --project demo-foodlink "npm test"
```

Use fictional users, donations, organizations, and pickup requests.

Never import real user data into emulator seed files.

---

## 6. Firestore Security and Authorization

Security rules are mandatory and must be treated as part of the feature implementation, not as a final optional step.

Follow the companion `firebase-security` skill.

### Authorization requirements

- Deny access by default.
- Verify authentication before protected operations.
- Validate user role and account status.
- Verify document ownership.
- Require active and verified NGO status for restricted NGO operations.
- Protect confidential pickup addresses and pickup codes.
- Prevent unauthorized changes to quantities and workflow states.
- Restrict administrative operations to authorized Admin accounts.
- Protect audit records against modification and deletion.
- Validate permitted fields and document relationships.
- Avoid trusting role or authorization values supplied by Flutter clients.

### Security testing

For each feature, test:

- Unauthenticated access.
- Unauthorized role access.
- Suspended account access.
- Unverified NGO access.
- Unauthorized document ownership.
- Invalid state transitions.
- Invalid quantity changes.
- Attempts to modify restricted fields.
- Access to private pickup details.
- Attempts to modify or delete audit records.

Test both successful and rejected operations using the Emulator Suite.

---

## 7. Notifications and Event Processing

Firestore notification records are the persistent source of truth.

FCM is an optional delivery mechanism.

### Notification principles

- Create notification records for relevant workflow events.
- Use consistent notification types and document structures.
- Associate notifications with the intended recipient.
- Prevent unauthorized notification reads and writes.
- Handle duplicate notification attempts where necessary.
- Maintain timestamps and read/unread status.
- Never assume a push notification was delivered successfully.
- Keep business operations independent of FCM delivery.

A successful pickup approval must remain successful even if push notification delivery fails.

### Expiry processing

Donation expiry must be based on authoritative deadline values.

The future backend architecture should use scheduled Functions for trusted expiry processing.

Until scheduled Functions are approved and deployed, clearly document the actual client-side expiry mechanism and its limitations.

---

## 8. Firebase Storage and App Check

### Storage

The planned Storage structure is:

```text
donations/
    {donationId}/
        {imageId}

ngoVerifications/
    {uid}/
        {documentId}
```

Requirements:

- Validate content type and file size.
- Restrict access by authenticated ownership and role.
- Keep NGO verification documents private.
- Avoid unrestricted public access.
- Use secure references rather than exposing private document URLs.
- Test upload, download, and deletion permissions in the emulator.

### App Check

When App Check is introduced:

- Configure the appropriate provider for each supported platform.
- Test enforcement before enabling it in any real environment.
- Protect supported Firebase services.
- Handle invalid or missing attestation appropriately.
- Never treat App Check as a replacement for Firestore rules or authentication.

Both Storage and App Check implementation must follow the approved project phase and Firebase configuration decisions.

---

## 9. Required Workflow for Every New Firebase Feature

Follow this sequence for every Firebase-backed feature or data-model change.

### Phase 1 — Requirements analysis

1. Consult the `foodlink-srs` skill.
2. Identify the relevant functional requirements (FR), business rules (BR), and test cases (TC).
3. Identify the affected user roles.
4. Review existing project implementation.
5. Identify security and privacy implications.
6. Check the decision register for unresolved decisions.

### Phase 2 — Architecture design

1. Define the required Firestore document structure.
2. Identify every field and its purpose.
3. Define who can read and write each field.
4. Identify whether the operation requires a trusted backend.
5. Define the repository interface and function contract.
6. Define validation and failure scenarios.
7. Update `docs/firebase/firebase-implementation-plan.md`.

### Phase 3 — Security implementation

1. Write or update Firestore security rules first.
2. Follow deny-by-default authorization.
3. Write positive and negative security tests.
4. Verify ownership, role, account status, and data validation.
5. Run tests against the Emulator Suite.

### Phase 4 — Backend implementation

1. Implement required Cloud Functions only when approved.
2. Validate authentication and authorization.
3. Implement transactional state changes.
4. Enforce quantity integrity and idempotency.
5. Record workflow events and audit history.
6. Handle notifications independently of business transactions.
7. Write unit and emulator integration tests.

### Phase 5 — Flutter integration

1. Add only required dependencies.
2. Define or update domain models.
3. Update repository interfaces.
4. Implement Firebase repository methods.
5. Connect state management.
6. Integrate the feature into existing screens.
7. Implement loading, success, empty, and error states.
8. Verify emulator-only configuration.

### Phase 6 — Verification and documentation

1. Run `flutter analyze`.
2. Run `flutter test`.
3. Run relevant Firestore rules tests.
4. Run backend unit and integration tests where applicable.
5. Verify allowed and forbidden workflow transitions.
6. Review privacy and authorization boundaries.
7. Update the traceability matrix.
8. Update relevant architecture and Firebase documentation.
9. Report exactly which files changed and which tests passed or failed.

---

## 10. FoodLink-Specific Development Rules

When working on FoodLink:

- Preserve the existing Flutter project structure and coding conventions.
- Review existing repositories and state-management classes before creating new ones.
- Reuse existing models, validators, and shared components.
- Do not duplicate existing Firebase functionality.
- Avoid unnecessary architectural rewrites.
- Do not introduce new services without an approved requirement.
- Do not silently change Firestore collection names or document schemas.
- Do not break existing authentication, Donor, NGO, Admin, or Guest workflows.
- Keep private and public information separated.
- Maintain consistency between the SRS, implementation plan, security rules, tests, and actual source code.
- Prefer simple, maintainable solutions appropriate for an academic semester project.
- Clearly distinguish implemented functionality from proposed architecture.

### Before modifying code

First provide:

1. Understanding of the requested feature.
2. Relevant existing implementation.
3. Identified requirements and affected files.
4. Architectural and security considerations.
5. Proposed implementation steps.
6. Dependencies or decisions requiring approval.

For straightforward, low-risk changes, avoid unnecessary approval overhead once the scope is clear.

Do not claim a feature is implemented, tested, secure, or deployed without verifying it.

---

## 11. Completion Criteria

A Firebase-backed feature is considered complete only when:

- Its requirements are identified and traceable.
- Its data model is documented.
- Its read/write permissions are defined.
- Security rules are implemented and tested.
- Backend validation and transactions are implemented where required.
- Flutter repositories and state management are integrated.
- Loading and error states are handled.
- Emulator tests pass.
- Existing workflows remain functional.
- Documentation reflects the actual implementation.
- No unauthorized production or billing changes have occurred.

**Final principle:** Security first, requirements before implementation, emulator-based verification, minimal architectural changes, and documentation that accurately reflects the real FoodLink application.