<!--
Markdown conversion of docs/requirements/FoodLink_SRS_Version_2.0.docx
(the .docx remains the authoritative original). Converted verbatim; no content was summarised or omitted.
Running page header in the original: "FOODLINK  |  SOFTWARE REQUIREMENTS SPECIFICATION  |  VERSION 2.0"
Running page footer in the original: "FoodLink SRS v2.0  •  Academic project baseline  •  Page <page number>"
-->

# FOODLINK

Smart Food Donation & Rescue Mobile Application  
**SOFTWARE REQUIREMENTS SPECIFICATION**  
**Version 2.0  |  Revised Product Scope**  
Course: Mobile Application Development (MAD)  
Program/Section: BSSE 5-2  
Submitted By: Iqtedar Hassan (SAP ID: 64280) and M. Adeel (SAP ID: 64010)  
Submitted To: Mr. Muhammad Usman  
Faculty of Computing, Riphah International University, Islamabad  
Target Platform: Flutter Android Mobile Application  
Backend: Firebase

*Prepared as the updated requirements baseline for a balanced, practical food-donation coordination product.*

---

## Document Control

| Item | Details |
|---|---|
| Document title | FoodLink — Software Requirements Specification |
| Version | 2.0 |
| Status | Revised baseline for team review and instructor approval |
| Product direction | Food donation coordination platform (Option A) |
| Scope level | Balanced: credible real-world workflows within an academic mobile-project boundary |
| Client platform | Flutter + Dart (Android-first) |
| Backend services | Firebase Authentication, Cloud Firestore, Cloud Storage, Cloud Functions and Firebase Cloud Messaging |
| Primary roles | Donor, NGO, Administrator; limited Guest access |
| Geographic pilot | One selected local community in Pakistan; exact pilot area to be confirmed |
| Supersedes | FoodLink Project Requirements & System Design, Version 1.0 (11 pages) |

### Version History

| Version | Change | Status |
|---|---|---|
| 1.0 | Initial student project scope: donor listings, NGO requests, deadline prioritization and basic administration. | Previous baseline |
| 2.0 | Clarifies Firebase architecture and adds food information, NGO verification, pickup exceptions, notifications, allocation controls, auditability and distribution outcomes. | Current proposed baseline |

### How to Read This SRS

Requirements are labelled Must, Should or Could. Must requirements define the balanced core release. Should requirements are important but may be simplified if the eight-week schedule becomes constrained. Could requirements are optional and must not delay the core workflow. Every requirement has a unique identifier so it can be traced to implementation and tests.

This document is a product and software requirements baseline, not legal advice, a food-safety certification, or proof of a real partnership. The team must confirm local food-handling obligations and pilot operating procedures before handling real food.

## 1. Introduction

### 1.1 Purpose

This SRS defines the functional and non-functional requirements for FoodLink Version 2.0. It guides product design, Flutter development, Firebase configuration, data modelling, security rules, testing, demonstration and future maintenance.

### 1.2 Product Vision

FoodLink is a mobile coordination platform that helps households, restaurants, bakeries, retailers and other donors publish surplus food and helps verified charitable organizations discover, request, collect and record the distribution of suitable donations. The system aims to reduce avoidable food waste and improve the reliability and traceability of donation coordination.

### 1.3 Problem Statement

Surplus food and community food needs often coexist, while coordination can depend on scattered calls, messages and informal contacts. This can cause delays, missed pickups, duplicate requests, unclear quantities, poor visibility of food handling information and limited evidence of what happened after collection. FoodLink provides a shared workflow for listing food, assessing suitability, agreeing on collection, recording exceptions and tracking distribution outcomes.

### 1.4 Objectives

- Provide a simple, accessible Flutter mobile experience for donors and NGOs.
- Allow donors to publish, update and manage surplus-food listings with useful food and pickup information.
- Allow verified NGOs to discover donations and request feasible quantities and pickup times.
- Prioritize eligible donations by safe-use deadline while showing enough information for human assessment.
- Prevent duplicate approvals, over-allocation and invalid status transitions through trusted backend logic.
- Coordinate pickup through scheduling, reminders, cancellation and no-show handling.
- Record collection and distribution quantities so the platform can measure outcomes.
- Provide administrators with verification, moderation, complaint and audit capabilities.
- Use Firebase services with server-enforced authorization and data validation.
- Protect private contact details, exact pickup locations and verification documents.

### 1.5 Success Measures

| Measure | Definition / target for pilot |
|---|---|
| Listing completeness | At least 95% of published donations contain all mandatory food, quantity and pickup fields. |
| Request integrity | No donation is over-allocated; concurrent request tests preserve available quantity. |
| Pickup outcome visibility | Every approved request ends in a recorded outcome: collected, cancelled, expired, no-show or disputed. |
| Verification coverage | Only approved/verified NGO accounts can submit live pickup requests. |
| Notification handling | Important in-app events are stored; push delivery failures do not corrupt transaction state. |
| Distribution reporting | Completed requests record collected and distributed quantities or an explicit exception. |
| Security | Role and ownership tests demonstrate that unauthorized users cannot read or change protected data. |

## 2. Scope and Boundaries

### 2.1 In Scope — Version 2.0 Balanced Release

- Donor, NGO and Administrator roles, plus a restricted Guest welcome/about experience.
- Registration, login, logout, email verification, password reset and role-based access.
- Donor and NGO profiles; NGO verification submission and administrator review.
- Donation creation, editing, cancellation, image upload and donation history.
- Food information: food type, preparation/packaging details where relevant, use-by/safe-use deadline, storage requirements, ingredients/allergens where known, packaging condition and donor declaration.
- NGO donation discovery, category/deadline/location-area filters and donation detail review.
- Pickup requests with requested quantity and proposed pickup time.
- Backend-enforced quantity reservation and no-over-allocation rules. Partial allocation is supported where a donation is marked as divisible by the donor.
- Donor approve/reject decisions, pickup scheduling, rescheduling and cancellation with reasons.
- Collection confirmation and actual quantity recording; a one-time pickup code may be used where feasible.
- Distribution outcome records, including quantity distributed, remaining quantity and exception/wastage reason.
- In-app notifications and push notifications for key events, subject to device permission and connectivity.
- Donation/request status history, basic complaints, admin moderation and audit records.
- Basic admin dashboard and pilot-level impact summary.
- Firebase-backed persistence and security controls.

### 2.2 Out of Scope for Version 2.0

- Separate volunteer accounts, volunteer recruitment, assignment and volunteer identity verification.
- Live GPS tracking, geofencing, route optimization or fleet management.
- AI/ML predictions, automated food-safety decisions or autonomous NGO matching.
- Online payments, sale of donated food, donor monetization or financial settlement.
- Automated legal verification of NGO registrations or government-system integration.
- IoT temperature sensors, continuous cold-chain monitoring or automatic food-quality certification.
- Public beneficiary profiles, individual recipient accounts or collection of sensitive beneficiary identities.
- Large-scale multi-country operations, multi-language production rollout or enterprise SLA guarantees.
- Full real-time chat, voice/video calling or WhatsApp automation.
- Complex multi-branch NGO operations; the data model should not prevent future expansion, but branch management is deferred.

### 2.3 Product Boundary and Safety Disclaimer

FoodLink coordinates information and transactions; it does not inspect, certify or guarantee that food is safe. Donors must provide accurate information and must not list food they know or reasonably suspect is unsafe. NGOs must independently assess suitability, storage and handling before accepting and distributing food. The application must display a clear notice that platform status or deadline ranking is not a food-safety approval.

### 2.4 Pilot Constraints

The first pilot is limited to one local community selected by the team. The app is Android-first. Demo accounts and sample data may be used for academic demonstrations, but must be clearly labelled and must not be represented as verified real-world partners. The balanced release should remain achievable within the available academic schedule.

## 3. Stakeholders, Actors and Permissions

| Actor | Description | Main permissions |
|---|---|---|
| Donor | Individual or business offering surplus food. | Manage own profile and donations; view requests for own donations; approve/reject; coordinate pickup; record cancellation and view history. |
| NGO | Charitable organization receiving and distributing food. | Manage organization profile; submit verification; browse donations; request available quantities; coordinate pickup; record collection/distribution; report issues. |
| Administrator | Authorized platform operator. | Review NGO verification; manage accounts; moderate donations; review complaints/disputes; view operational metrics; record administrative actions. |
| Guest | Unauthenticated visitor. | View welcome/about and general safety guidance; register or log in. Cannot access private donation details, addresses, contacts or actions. |

### 3.1 Authorization Principles

- Every protected operation must be authenticated and authorized on the backend, not only hidden in the Flutter interface.
- A donor may modify only their own profile and donations.
- An NGO may access only its own organization data, requests and authorized pickup details.
- Only verified and active NGOs may submit requests for live donations.
- Only the owner donor may approve or reject requests for their donation.
- Only the relevant NGO may confirm collection and distribution for its approved request.
- Only authorized administrators may review verification, suspend accounts, moderate listings or resolve complaints.
- Administrative access must be limited, logged and protected with stronger account controls.

## 4. Assumptions, Dependencies and Business Rules

### 4.1 Assumptions

- The initial pilot area and participating organizations will be selected by the project team.
- Firebase project configuration, billing limits and service availability will be reviewed before deployment.
- Users have an Android device and intermittent internet access; the app must handle network failures clearly.
- Donors can provide a pickup area and a safe-use deadline; exact pickup address is shared only with an authorized party after approval.
- The organization verification process is a manual administrator review for the pilot.
- Food categories and required information may differ; forms should show category-relevant fields without claiming regulatory completeness.

### 4.2 Core Business Rules

| ID | Rule |
|---|---|
| BR-01 | A donation must have a positive quantity, a unit, a valid future pickup window and a safe-use deadline later than the listing time. |
| BR-02 | A donation must not appear in available search results after it is cancelled, fully reserved, expired or otherwise unavailable. |
| BR-03 | Deadline prioritization is informational; it must not be described as food-safety certification. |
| BR-04 | Only active, verified NGOs may create pickup requests. |
| BR-05 | The requested quantity must be positive and cannot exceed the currently available quantity. |
| BR-06 | A donation may accept multiple approved requests only when the donor marks it divisible and the total active reserved quantity remains within the available quantity. |
| BR-07 | If a donation is non-divisible, only one active approved request may reserve it. |
| BR-08 | Reservation, approval and quantity updates must be atomic and server-enforced to prevent race conditions. |
| BR-09 | A pending request does not reserve quantity unless the product's reservation policy explicitly sets a short temporary hold; the MVP default is no quantity hold until approval. |
| BR-10 | An approved request must have a scheduled pickup window and must reach a recorded final outcome. |
| BR-11 | A request cannot be marked Delivered before it has been marked Collected. |
| BR-12 | Collected and distributed quantities must be non-negative and must not exceed the approved quantity unless an administrator records an audited correction. |
| BR-13 | Cancellation requires a reason and must notify the affected party. |
| BR-14 | A donation is automatically expired when its safe-use deadline or pickup cutoff is reached, according to the configured policy. |
| BR-15 | Only authorized participants may view exact pickup address and private contact details. |
| BR-16 | Every sensitive status transition and administrative action must create an immutable audit/history record. |
| BR-17 | A review may be submitted only by a participant in a completed transaction; reviews are subject to moderation. |
| BR-18 | No individual beneficiary identity is required for distribution reporting; aggregate counts are preferred. |

## 5. Functional Requirements

Priority: Must = core balanced release; Should = important if schedule permits; Could = optional enhancement. The requirements below extend and reorganize the original FR-01 to FR-28 without removing the valid donor/NGO workflow.

### 5.1 Authentication and Account Management

| ID | Requirement | Priority |
|---|---|---|
| FR-01 | The system shall allow donors and NGO representatives to register using required identity/contact details and a password through Firebase Authentication. | Must |
| FR-02 | The system shall allow registered users to sign in and sign out securely. | Must |
| FR-03 | The system shall provide email verification and password reset flows. | Must |
| FR-04 | The system shall assign and enforce the account role (Donor, NGO or Administrator) using trusted server-controlled data; users shall not be able to self-assign Administrator. | Must |
| FR-05 | The system shall display role-specific navigation and dashboards. | Must |
| FR-06 | Users shall be able to view and update permitted profile details. | Should |
| FR-07 | The system shall support account deactivation or suspension by an authorized administrator, with a recorded reason. | Must |
| FR-08 | The system shall prevent suspended, disabled or unverified accounts from performing restricted actions. | Must |
| FR-09 | The system shall provide clear account, verification and authentication error messages without revealing sensitive account-existence information unnecessarily. | Must |

### 5.2 Donor Profile and Donation Management

| ID | Requirement | Priority |
|---|---|---|
| FR-10 | A donor shall create a donation listing with food name, category, quantity, unit, safe-use/use-by deadline, pickup availability, general pickup area and notes. | Must |
| FR-11 | A donor shall identify whether the donation is divisible into multiple allocations or must be collected as one lot. | Must |
| FR-12 | A donor shall provide relevant food information, including food type/state, preparation or packaging time where applicable, storage method, ingredients/allergens where known, packaging condition and a safety declaration. | Must |
| FR-13 | A donor shall upload actual photographs of the donation; the system shall validate file type and size. | Should |
| FR-14 | A donor shall view their own donation listings, quantities, requests and statuses. | Must |
| FR-15 | A donor shall edit or cancel a donation only when its current status and reservation state permit the action. | Must |
| FR-16 | A donor shall see requests for their donations, including NGO identity/verification status, requested quantity and proposed pickup time. | Must |
| FR-17 | A donor shall approve or reject a pending request and provide a rejection reason where appropriate. | Must |
| FR-18 | A donor shall confirm or update the pickup window and provide authorized pickup instructions after approval. | Must |
| FR-19 | A donor shall view a chronological history of important donation and request events. | Should |

### 5.3 NGO Verification and Organization Profile

| ID | Requirement | Priority |
|---|---|---|
| FR-20 | An NGO representative shall create an organization profile with organization name, contact person, official contact details, address/area, service area and organization description. | Must |
| FR-21 | An NGO shall submit supporting verification information/documents for manual administrator review. | Must |
| FR-22 | The system shall maintain verification states: Draft, Pending Review, Verified, Rejected and Suspended. | Must |
| FR-23 | An administrator shall approve or reject an NGO verification submission and record a decision reason, reviewer and timestamp. | Must |
| FR-24 | The system shall restrict live pickup requests to verified and active NGOs. | Must |
| FR-25 | An NGO shall be able to view verification status and the reason for rejection, and resubmit corrected information where allowed. | Should |

### 5.4 NGO Discovery and Pickup Requests

| ID | Requirement | Priority |
|---|---|---|
| FR-26 | A verified NGO shall browse eligible donation listings without seeing private donor contact details or exact pickup addresses before approval. | Must |
| FR-27 | The NGO shall filter listings by category, deadline, general area, quantity and pickup availability. | Must |
| FR-28 | The system shall prioritize eligible donations with the earliest safe-use deadline and display the deadline clearly. | Must |
| FR-29 | The NGO shall view donation details needed to assess suitability, including food information, quantity, storage needs, photographs and pickup window. | Must |
| FR-30 | The NGO shall submit a pickup request specifying requested quantity and proposed pickup date/time. | Must |
| FR-31 | The system shall reject requests for unavailable, expired, cancelled or insufficient-quantity donations. | Must |
| FR-32 | An NGO shall view its own requests and cancel a pending request with a reason. | Must |
| FR-33 | An NGO shall request a pickup reschedule for an approved request; the change shall require donor confirmation. | Should |

### 5.5 Reservation, Quantity Allocation and Status Management

| ID | Requirement | Priority |
|---|---|---|
| FR-34 | The system shall maintain total, reserved, collected and remaining quantities for each donation or allocation. | Must |
| FR-35 | The backend shall enforce allocation limits atomically so simultaneous approvals cannot over-reserve a donation. | Must |
| FR-36 | For divisible donations, the system shall allow more than one active approved request if the combined reserved quantity does not exceed the donation quantity. | Must |
| FR-37 | For non-divisible donations, the system shall allow no more than one active approved request. | Must |
| FR-38 | The system shall maintain separate donation and pickup-request statuses and validate all transitions. | Must |
| FR-39 | The system shall record actor, timestamp, previous state, new state and reason for important transitions. | Must |
| FR-40 | The system shall prevent a request from moving to Delivered before Collected. | Must |
| FR-41 | The system shall provide clear success/failure feedback and must not display an operation as successful until the backend confirms it. | Must |

### 5.6 Pickup Coordination and Exception Handling

| ID | Requirement | Priority |
|---|---|---|
| FR-42 | After approval, the system shall show the confirmed pickup window and authorized pickup details to the donor and relevant NGO. | Must |
| FR-43 | The NGO shall record collection, collection time and actual quantity collected. | Must |
| FR-44 | The system should support one-time pickup-code confirmation between donor and NGO; if omitted from the academic build, both parties must still have a clear confirmation process. | Should |
| FR-45 | A donor or NGO shall be able to request cancellation of an approved pickup with a reason; the other party shall be notified and reservation quantities shall be released only according to the cancellation rules. | Must |
| FR-46 | The system shall support no-show reporting by the affected party after the scheduled pickup window and record evidence/notes where appropriate. | Should |
| FR-47 | The system shall support pickup rescheduling with acceptance by the other party. | Should |
| FR-48 | The system shall automatically expire eligible donations and requests when their configured deadlines pass, and release reservations where policy permits. | Must |
| FR-49 | The system shall record food rejected at collection with a reason such as condition mismatch, packaging concern, temperature/storage concern or other issue. | Should |

### 5.7 Distribution and Impact Records

| ID | Requirement | Priority |
|---|---|---|
| FR-50 | After collection, the NGO shall record distribution completion and the quantity distributed. | Must |
| FR-51 | The NGO shall record remaining quantity and an exception reason when food is not fully distributed, such as retained, spoiled, rejected or otherwise disposed of. | Must |
| FR-52 | The system shall capture distribution date and an aggregate beneficiary count where the NGO can reasonably provide it. | Should |
| FR-53 | The system shall provide each donor and NGO with a history of completed, cancelled, expired and disputed transactions they participated in. | Must |
| FR-54 | The admin dashboard shall provide basic aggregate measures such as donations created, quantity listed, quantity collected, quantity distributed and expired/cancelled donations. | Should |

### 5.8 Notifications

| ID | Requirement | Priority |
|---|---|---|
| FR-55 | The system shall create in-app notifications for new pickup requests, approval/rejection, schedule changes, cancellation, collection, distribution, expiry and verification decisions. | Must |
| FR-56 | The system should send push notifications through Firebase Cloud Messaging for important events when a device has a valid notification token and permission. | Should |
| FR-57 | Users shall be able to view notifications and mark them as read. | Must |
| FR-58 | Notification failure shall not reverse or corrupt the underlying donation/request transaction. | Must |
| FR-59 | The system shall avoid exposing private pickup addresses or sensitive verification data in notification text. | Must |

### 5.9 Complaints, Moderation and Reputation

| ID | Requirement | Priority |
|---|---|---|
| FR-60 | A donor or NGO shall be able to report a donation, account or transaction issue using a category and description. | Should |
| FR-61 | An administrator shall review reports, record a resolution and update report status. | Should |
| FR-62 | An administrator shall hide or remove inappropriate donation listings and record the reason and action history. | Must |
| FR-63 | The system should support ratings/reviews only after a completed transaction; reviews must be reportable and moderatable. | Could |

### 5.10 Administration

| ID | Requirement | Priority |
|---|---|---|
| FR-64 | An administrator shall view and search user accounts, NGO verification submissions, donation listings, pickup requests and complaints. | Must |
| FR-65 | An administrator shall approve, reject or suspend NGO verification with a reason and audit record. | Must |
| FR-66 | An administrator shall suspend or reactivate accounts according to policy and record the reason. | Must |
| FR-67 | An administrator shall review and moderate reported listings and complaints. | Should |
| FR-68 | The system shall maintain an audit log of sensitive administrator actions and important transaction changes. | Must |
| FR-69 | The administrator shall view a basic operational dashboard and impact summary. | Should |

### 5.11 Guest and General Information

| ID | Requirement | Priority |
|---|---|---|
| FR-70 | The app shall provide a welcome/about screen explaining FoodLink's purpose and how the donation process works. | Should |
| FR-71 | The app shall provide general food-safety guidance and clearly state that FoodLink does not certify food as safe. | Must |
| FR-72 | Guests shall be directed to registration/login before accessing private donation information or performing actions. | Must |

## 6. Workflows and Status Model

### 6.1 End-to-End Donation Workflow

1. Donor registers, verifies their email and completes the donor profile.
2. Donor creates a donation, provides required food information, quantity, divisibility, safe-use deadline and pickup window, then publishes it.
3. The backend validates the listing and makes it visible to verified NGOs if it is eligible.
4. NGO reviews food and pickup information, chooses a feasible quantity and proposes a pickup time.
5. Donor reviews the NGO and request, then approves or rejects it.
6. On approval, backend logic reserves the requested quantity atomically and reveals exact pickup details only to the authorized parties.
7. The parties coordinate pickup; changes, cancellations and reminders are recorded.
8. NGO confirms collection and actual quantity collected. A pickup code may provide additional confirmation.
9. NGO records distribution quantity, remaining quantity and any exception.
10. The transaction is completed and contributes to the participant's history and aggregate impact measures.

### 6.2 Request Statuses

| Status | Meaning | Allowed next outcomes (subject to rules) |
|---|---|---|
| Pending | NGO request submitted; awaiting donor decision. | Approved, Rejected, Cancelled, Expired |
| Approved | Donor accepted and quantity reserved. | Scheduled, Cancelled, No-show, Disputed |
| Scheduled | Pickup time confirmed. | Collected, Cancelled, No-show, Disputed |
| Collected | NGO recorded collection and actual quantity. | Delivered, Disputed |
| Delivered | NGO recorded distribution outcome. | Completed / closed |
| Rejected | Donor declined the request. | Terminal |
| Cancelled | Request cancelled with reason. | Terminal or admin-reviewed |
| Expired | Request passed its allowed time window. | Terminal |
| No-show | Pickup did not occur in the scheduled window and was reported. | Rescheduled, Cancelled, Disputed |
| Disputed | A participant reported an unresolved issue. | Resolved, Cancelled, other admin decision |

### 6.3 Donation Statuses

| Status | Meaning |
|---|---|
| Draft | Donor has not published the listing. |
| Available | Published and has quantity available for requests. |
| Partially Reserved | Some quantity is reserved; remaining quantity may still be requested if divisible. |
| Reserved | All quantity is reserved or a non-divisible donation has an approved request. |
| Partially Collected | Some allocated quantity has been collected. |
| Collected | All available donation quantity has been collected or collection is closed. |
| Completed | Distribution outcomes have been recorded for the donation. |
| Expired | Safe-use deadline or configured cutoff passed. |
| Cancelled | Donor cancelled the listing under permitted rules. |
| Under Review | Listing is temporarily hidden due to a report or moderation action. |

Implementation note: donation and request statuses are separate. A donation may have several requests when divisible. Statuses must be updated by trusted backend operations and recorded in history; the Flutter client must not directly set arbitrary status values.

### 6.4 Cancellation, Expiry and Dispute Rules

- Pending requests can be cancelled by the requesting NGO; donors may reject them.
- Approved/scheduled cancellations require a reason and notification to the other party.
- A reservation is released only after the backend validates the cancellation and updates the allocation in one atomic operation.
- If a scheduled pickup is missed, a no-show report may be submitted; the system must not automatically blame either party.
- Expired food must not be newly requested. Existing reservations must be flagged for review or closed according to the configured cutoff policy.
- Disputed transactions remain visible to authorized participants and administrators until resolved.
- Administrative corrections must preserve the original event history.

## 7. Non-Functional Requirements

| ID | Requirement | Acceptance / verification |
|---|---|---|
| NFR-01 Usability | The app shall use consistent navigation, clear labels, readable typography, understandable status labels and confirmation for destructive actions. | Usability walkthrough with first-time testers; core task completion without developer guidance. |
| NFR-02 Security | Firebase Authentication shall be used for identity; Firestore/Storage access shall be protected by Security Rules and trusted server-side functions. | Attempt unauthenticated, wrong-role and wrong-owner reads/writes; all must be denied. |
| NFR-03 Privacy | Exact pickup addresses, private contacts and NGO verification files shall be accessible only to authorized users and administrators. | Inspect Firestore/API responses, Storage rules and notification payloads. |
| NFR-04 Data integrity | Quantities, ownership, deadlines, status transitions and reservations shall be validated by trusted backend logic. | Negative tests, simultaneous approval tests and invalid transition tests. |
| NFR-05 Performance | Common list/detail operations should feel responsive under normal pilot network conditions; large lists shall be paginated. | Record test device, network and response times; define measured targets after baseline testing. |
| NFR-06 Reliability | The app shall show clear errors for failed requests and shall not display unconfirmed success. | Test network interruption, Cloud Function failure and Firebase unavailability. |
| NFR-07 Compatibility | The app shall be tested on the selected Android emulator and at least one physical Android device if available. | Record OS/device versions and test results. |
| NFR-08 Maintainability | Flutter UI, state management, Firebase access, validation and business workflows shall be separated into maintainable modules. | Code review and documented project structure. |
| NFR-09 Validation | Required fields, file types/sizes, quantity units, dates, contact fields and state transitions shall be validated on client and trusted backend. | Positive and negative validation test cases. |
| NFR-10 Auditability | Important status changes and administrative actions shall include actor, timestamp, action and relevant record reference. | Audit record inspection and unauthorized modification tests. |
| NFR-11 Accessibility | Text contrast, touch target size, scalable text and meaningful labels shall support users with varied abilities. | Manual accessibility review on core screens. |
| NFR-12 Localization readiness | User-facing strings should be centralized so English and Urdu can be supported later. | Inspect string resources; full Urdu translation is not required for MVP. |
| NFR-13 Backup and recovery | The team shall define Firebase backup/export and recovery procedures appropriate to the project environment. | Document and, where available, test a restore/export procedure. |
| NFR-14 Data retention | The product shall define retention/deletion handling for inactive accounts, reports, verification files and transaction history. | Document retention rules and test permitted deletion flows. |
| NFR-15 Documentation | The project shall include setup, Firebase configuration, data model, Security Rules, deployment and test instructions. | A new team member can follow the README and run the project. |

## 8. Firebase Technology Architecture

### 8.1 Selected Technology Stack

| Technology | Purpose |
|---|---|
| Flutter + Dart | Android mobile application, navigation, forms, dashboards and state management. |
| Firebase Authentication | Email/password sign-in, email verification, password reset and identity tokens. |
| Cloud Firestore | Users, NGO profiles, donations, requests, allocations, notifications, history, complaints and audit metadata. |
| Firebase Cloud Storage | Donation photographs and private NGO verification documents. |
| Cloud Functions for Firebase | Trusted business logic, transactional allocation, status transitions, scheduled expiry, notification triggers and admin workflows. |
| Firebase Cloud Messaging (FCM) | Push notifications to registered devices. |
| Firebase App Check | App attestation to reduce unauthorized client access where supported and configured. |
| Firebase Emulator Suite | Local development and testing of Auth, Firestore, Storage and Functions. |
| GitHub | Version control, collaboration and change history. |

### 8.2 Logical Architecture

| Layer | Responsibilities |
|---|---|
| Flutter presentation layer | Donor/NGO/Admin screens, form validation, navigation, loading/error states, notification display. |
| Authentication layer | Firebase Auth identity, verified email state, sign-in/out and password recovery. |
| Trusted business layer | Cloud Functions validate roles/ownership, enforce allocation rules, perform status transitions and write audit/history events. |
| Data layer | Cloud Firestore stores structured application records; Cloud Storage stores media and private documents. |
| Messaging layer | FCM and in-app notification records inform users about important events. |
| Security layer | Firestore Rules, Storage Rules, App Check, least-privilege IAM, secret management and admin controls. |

### 8.3 Architecture and Security Rules

- Flutter must not connect to a separate SQL database or contain privileged service-account credentials.
- Sensitive operations such as approving requests, allocating quantity, confirming collection, changing roles, verifying NGOs and resolving disputes must be performed through trusted Cloud Functions or equivalent trusted server-side logic.
- Firestore Security Rules must default to deny and explicitly permit only the required user/role/ownership access.
- Clients must not be able to set their own role to Administrator or mark their NGO as Verified.
- Cloud Storage rules must validate authenticated access, ownership, allowed content types and maximum file sizes.
- NGO verification documents must be private; public download URLs must not be used for sensitive documents.
- Cloud Functions must validate all input independently; client-side validation is not a security boundary.
- Use Firestore transactions/batched writes where required to keep allocation, request state and audit records consistent.
- Use server timestamps for authoritative event times.
- FCM delivery is best-effort; the in-app notification record is the durable source for notification history.
- Use separate Firebase projects/environments for development and production if the project is deployed beyond a demo.

## 9. Proposed Firestore Data Model

The following is a logical data model. Collection names and document fields may be adjusted during implementation, but access boundaries and relationships must be preserved. Avoid duplicating sensitive fields into public listing documents.

| Collection | Representative fields | Access / notes |
|---|---|---|
| users/{uid} | uid, displayName, email, phone, role, accountStatus, emailVerified, createdAt, updatedAt | User reads permitted profile; role/status changes restricted to trusted admin logic. |
| ngoProfiles/{uid} | organizationName, contactPerson, officialEmail, phone, address, serviceArea, description, verificationStatus, createdAt | Owned by NGO; verification state controlled by admin/server. |
| ngoVerifications/{id} | ngoUid, documentStoragePaths, submittedAt, status, reviewerUid, reviewedAt, decisionReason | Private; NGO and authorized admin only. |
| donations/{donationId} | donorUid, foodName, category, foodType, totalQuantity, unit, divisible, reservedQuantity, collectedQuantity, remainingQuantity, safeUseDeadline, pickupStart, pickupEnd, generalArea, privateAddressRef, storageMethod, ingredients, allergens, packagingCondition, declarationAccepted, status, createdAt | Public/verified- NGO listing fields separated from private pickup details; server owns computed quantities/status. |
| donationImages/{id} or donation image metadata | donationId, donorUid, storagePath, contentType, sizeBytes, createdAt | Actual image in Storage; metadata references stored in Firestore. |
| pickupRequests/{requestId} | donationId, ngoUid, requestedQuantity, proposedPickupTime, confirmedPickupTime, status, reason, createdAt, updatedAt | Participants and authorized admin only; server validates transitions. |
| allocations/{allocationId} | donationId, requestId, ngoUid, reservedQuantity, collectedQuantity, allocationStatus | Created/updated by trusted backend in transaction. |
| pickupEvents/{eventId} | requestId, eventType, actorUid, eventAt, quantity, reason, notes | Append-only event history; avoid client edits. |
| distributionRecords/{recordId} | requestId, ngoUid, quantityDistributed, quantityRemaining, beneficiaryCount, distributionAt, exceptionReason | NGO writes through trusted validation; aggregate beneficiary data only. |
| notifications/{notificationId} | recipientUid, type, title, body, relatedEntityId, readAt, createdAt | Recipient can read/update read state; creation is server-controlled. |
| deviceTokens/{id} | uid, token, platform, updatedAt | Private; user can manage own device token. |
| complaints/{complaintId} | reporterUid, relatedDonationId, relatedRequestId, category, description, status, assignedAdminUid, resolution, createdAt, resolvedAt | Reporter and authorized admin access; restricted evidence storage. |
| reviews/{reviewId} | transactionId, authorUid, subjectUid, rating, comment, moderationStatus, createdAt | Only completed participants can submit; moderation controls visibility. |
| auditLogs/{logId} | actorUid, actorRole, action, entityType, entityId, timestamp, reason, metadata | Append-only; admin-only read; server-created. |

### 9.1 Data Modelling Notes

- Use Firebase Auth UID as the stable identity key for user-owned documents.
- Store timestamps as Firestore Timestamp values and quantities as numeric values with explicit units.
- Do not rely on client-calculated remaining quantity; compute and update it in trusted transactional logic.
- Use server-generated IDs and server timestamps for critical records.
- Keep private pickup details in a restricted document or access-controlled fields rather than returning them in public browse queries.
- Define Firestore composite indexes for the supported search/filter combinations.
- Use pagination for donation, request, notification and admin lists.
- Avoid storing unnecessary personal or beneficiary information.

## 10. Proposed Cloud Functions and Application Operations

| Operation / function | Purpose | Security / consistency requirement |
|---|---|---|
| createDonation | Validate and publish a donor listing. | Authenticated donor; validate declaration, deadline, quantity and fields. |
| submitPickupRequest | Create NGO request. | Verified active NGO; donation eligible; quantity available. |
| decidePickupRequest | Approve/reject request. | Owner donor only; atomic reservation and status update. |
| reschedulePickup | Request/confirm new pickup time. | Relevant participant; other party confirmation. |
| cancelRequest | Cancel pending/approved request. | Participant authorization; reason; atomic reservation release. |
| confirmCollection | Record collected quantity and event. | Relevant NGO; approved/scheduled request; quantity validation; optional pickup code. |
| recordDistribution | Record distributed/remaining quantity. | Relevant NGO; request already collected; quantity reconciliation. |
| expireDonations | Scheduled expiry check. | Server schedule; update eligible records and release/flag reservations according to policy. |
| submitNGOVerification | Submit verification metadata/documents. | NGO owner; private Storage paths; required fields. |
| reviewNGOVerification | Approve/reject verification. | Admin only; decision reason and audit event. |
| createNotification | Create durable in-app event and send FCM. | Server-triggered; do not include private details. |
| moderateComplaint | Resolve complaint or moderate listing. | Admin only; audit every decision. |

The precise callable/HTTP function names are implementation choices. The required behavior and authorization rules are normative.

## 11. UI / UX Requirements and Screen Inventory

### 11.1 General UX Principles

- Keep the donor and NGO journeys simple and task-focused; avoid unnecessary dashboard clutter.
- Use consistent green as the primary action color, with clear contrast and accessible text.
- Use explicit status labels and short explanations rather than relying on color alone.
- Show loading, empty, offline, success and error states for data-driven screens.
- Confirm destructive actions such as cancellation and account suspension.
- Preserve user-entered form data after recoverable network failures where practical.
- Ask for notification and location permissions only when the related feature is introduced and explain why.
- Do not expose exact addresses or private phone numbers in public listing cards.

### 11.2 Donor Screens

- Welcome, login, registration and password recovery.
- Donor home/dashboard with active donations, pending requests and urgent items.
- Create/edit donation form with food details, quantity, divisibility, deadline, pickup window and photographs.
- My Donations list and donation detail/status history.
- Pickup request review with NGO verification indicator and requested quantity.
- Pickup coordination screen with confirmed time and private details after approval.
- Notifications and profile/settings.

### 11.3 NGO Screens

- NGO registration and organization profile.
- Verification submission/status screen.
- Donation discovery with category, deadline, quantity and area filters.
- Donation details with food/storage information and permitted pickup details.
- Request quantity and proposed pickup time form.
- My Requests with pending, approved, scheduled, collected, delivered and exception states.
- Collection confirmation and distribution outcome form.
- Notifications, history and profile/settings.

### 11.4 Administrator Screens

- Secure administrator sign-in and dashboard.
- NGO verification queue and document review.
- User and account status management.
- Donation listing moderation.
- Complaint/dispute queue and resolution.
- Donation/request monitoring and audit history.
- Basic impact and operational summary.

The project remains a mobile application. The administrator experience is an admin-only mobile area for Version 2.0; a separate web admin dashboard is not required.

## 12. API / Firebase Access Contract

Because Firebase is the backend, the application does not use the previous Node.js/Express REST API as its primary backend. Flutter uses Firebase client SDKs for permitted reads and writes, and invokes Cloud Functions for trusted operations. The following is a logical operation list, not a commitment to a specific transport style.

| Operation | Caller | Expected result |
|---|---|---|
| register / signIn / signOut / resetPassword | Guest / user | Firebase Auth identity and session lifecycle. |
| getMyProfile / updateMyProfile | Authenticated user | Own permitted profile data. |
| createDonation / updateDonation / cancelDonation | Donor | Validated donation change and history event. |
| browseDonations / getDonationDetails | Verified NGO | Eligible listing data; no unauthorized private fields. |
| submitPickupRequest / listMyRequests | Verified NGO | Pending request and own request history. |
| decidePickupRequest | Donor owner | Atomic approval/rejection and reservation update. |
| requestReschedule / respondToReschedule | Relevant donor or NGO | Confirmed or declined pickup schedule. |
| cancelPickupRequest | Relevant participant | Cancellation and reservation release under rules. |
| confirmCollection | Assigned NGO | Collection event and actual collected quantity. |
| recordDistribution | Assigned NGO | Distribution record and final outcome. |
| submitVerification / reviewVerification | NGO / Admin | Verification submission and decision. |
| listNotifications / markNotificationRead | Recipient | In-app notification history. |
| submitComplaint / resolveComplaint | User / Admin | Complaint lifecycle and audit event. |
| getAdminOverview | Admin | Authorized aggregate dashboard data. |

## 13. Security, Privacy and Abuse Prevention

### 13.1 Authentication and Authorization

- Use Firebase Authentication; require verified email for restricted actions where appropriate.
- Use custom claims or trusted server-controlled role records for privileged role enforcement. Never trust a role value supplied by the client.
- Use least-privilege Firestore and Storage Security Rules.
- Protect administrator accounts and restrict admin creation to a trusted project owner process.
- Re-check ownership and current status inside every trusted function before changing a record.

### 13.2 Data Protection

- Exact pickup address and private phone details are revealed only after an approved request and only to the involved donor and NGO.
- Verification documents are stored privately and served only to the submitting NGO and authorized administrators.
- FCM notifications must not include private address, phone or identity-document information.
- Collect only the personal information needed to coordinate donations and comply with the pilot's operational needs.
- Define account deletion/deactivation and retention rules that preserve necessary transaction/audit integrity without retaining unnecessary personal data.

### 13.3 Abuse and Operational Controls

- Rate-limit sensitive callable/HTTP operations where feasible and validate request sizes.
- Use App Check where supported to reduce abuse from unauthorized clients.
- Validate uploaded file content, size and storage path; do not trust filename extensions.
- Prevent duplicate submissions using idempotency/request keys or server-side duplicate checks.
- Record suspicious repeated cancellations, no-shows and reports for administrator review.
- Do not automatically penalize users solely on an unverified complaint.

## 14. Testing and Acceptance Criteria

Testing must cover normal workflows and failure/abuse scenarios. Firebase Emulator Suite should be used for repeatable Auth, Firestore, Storage and Functions tests where practical.

| Test ID | Scenario | Expected result |
|---|---|---|
| TC-01 | Register donor and NGO with valid data. | Correct Firebase Auth account and server-controlled role/profile are created. |
| TC-02 | Attempt to self-assign Admin or Verified NGO status. | Client write is denied; only trusted admin process can grant status. |
| TC-03 | Unverified NGO submits pickup request. | Request is rejected by trusted backend. |
| TC-04 | Donor creates listing with valid food and pickup information. | Listing is saved and appears to eligible NGOs. |
| TC-05 | Create listing with missing required fields, negative quantity or invalid deadline. | Validation rejects the listing and provides clear feedback. |
| TC-06 | Guest or unrelated NGO requests exact pickup address. | Private details are not returned. |
| TC-07 | NGO submits valid pickup request. | Pending request is stored and donor is notified. |
| TC-08 | Donor approves request for non-divisible donation. | One request is approved and full quantity is reserved. |
| TC-09 | Two NGOs are approved concurrently for a divisible donation. | Atomic backend logic prevents total reservations exceeding available quantity. |
| TC-10 | Request quantity exceeds remaining quantity. | Backend rejects the request/approval without changing totals. |
| TC-11 | Donor cancels an approved request. | Reason is recorded, parties notified and reservation released according to rules. |
| TC-12 | Pickup window passes without collection. | Request/donation is flagged as expired or no-show according to policy; history is preserved. |
| TC-13 | NGO attempts Delivered before Collected. | Backend rejects invalid transition. |
| TC-14 | NGO records collected quantity greater than approved quantity. | Backend rejects the update. |
| TC-15 | NGO records distribution outcome. | Distributed/remaining quantities are validated and saved. |
| TC-16 | FCM delivery fails. | Transaction remains correct; in-app notification remains available. |
| TC-17 | Unauthorized user edits another user's donation/request. | Firestore Rules or Cloud Function rejects the operation. |
| TC-18 | Upload unsupported or oversized file. | Storage rules/function rejects the upload. |
| TC-19 | Admin rejects NGO verification. | Decision reason, reviewer and timestamp are recorded; NGO cannot request donations. |
| TC-20 | Admin moderates a listing or complaint. | Action is authorized and audit history is created. |
| TC-21 | Network disconnects during a critical action. | App shows pending/failure state and does not falsely show success; retry does not duplicate the transaction. |
| TC-22 | User logs out and opens a protected screen. | Session is cleared and protected content is inaccessible. |
| TC-23 | Donation reaches safe-use deadline. | It is excluded from new eligible search results and status is updated by backend policy. |
| TC-24 | Review submitted for a non-completed transaction. | Submission is rejected. |

### 14.1 Release Acceptance Criteria

- The core donor-to-NGO workflow is functional using Firebase-backed data.
- Only verified active NGOs can submit pickup requests.
- Food and pickup information is captured and displayed with a clear safety disclaimer.
- Quantity allocation is transaction-safe and passes concurrency tests.
- Donation and request statuses remain separate and valid.
- Cancellation, expiry and pickup exception paths are tested.
- Private pickup details and verification documents are protected by rules.
- In-app notifications work; push notifications are attempted where configured and permitted.
- Collection and distribution outcomes are recorded.
- Admin verification/moderation actions are logged.
- The app passes the agreed Android device/emulator test plan and includes setup documentation.

## 15. Development Plan — Balanced Academic Delivery

| Stage | Suggested schedule | Deliverables |
|---|---|---|
| 1. Requirements and design | Week 1 | Confirm pilot assumptions; use cases; workflows; screen wireframes; Firestore model; role/access matrix. |
| 2. Flutter foundation | Week 2 | Navigation, theme, authentication screens, donor/NGO shells and sample-data prototype. |
| 3. Core donation workflow | Week 3 | Donation create/edit/list/detail; food information; NGO browse/filter; pickup request UI. |
| 4. Firebase foundation | Week 4 | Firebase Auth, Firestore, Storage setup; Security Rules; profile and donation integration. |
| 5. Trusted workflows | Week 5 | Cloud Functions for request decisions, quantity reservation, status transitions and audit/history. |
| 6. Pickup and notifications | Week 6 | Pickup scheduling/cancellation, collection/distribution records, in-app notifications and FCM where feasible. |
| 7. Admin and hardening | Week 7 | NGO verification, moderation, reports, privacy/security tests, concurrency and failure tests. |
| 8. Stabilization and submission | Week 8 | UI polish, Android testing, bug fixes, Firebase configuration guide, SRS/UML/test evidence and demo rehearsal. |

### 15.1 Scope Control

If time becomes limited, preserve authentication/roles, donation creation, NGO verification, request approval, atomic allocation, pickup outcome, privacy rules and core testing. Simplify or defer reviews, advanced complaint workflows, push-notification polish, maps, multi-branch management and advanced analytics. Do not remove server-side authorization or quantity integrity to save time.

## 16. Risks and Mitigation

| Risk | Impact | Mitigation |
|---|---|---|
| Firebase Security Rules are too permissive | Private data exposure or unauthorized changes. | Start with deny-by-default rules; test every role/ownership case in Emulator Suite. |
| Client performs critical allocation logic | Over-allocation and inconsistent records. | Use trusted Cloud Functions and Firestore transactions. |
| Food information is incomplete or inaccurate | NGO may make an unsafe or unsuitable decision. | Require donor declaration and relevant fields; show safety disclaimer; NGO inspects before acceptance. |
| NGO verification is slow | Legitimate NGOs cannot use request features promptly. | Use a clear pending state, admin queue and demo verified accounts for academic testing. |
| Pickup no-show or cancellation | Food may expire and participants lose trust. | Scheduling, reminders, cancellation reason, no-show reporting and expiry rules. |
| Push notification not delivered | Users miss an event. | Persist in-app notifications; treat FCM as best-effort. |
| Firebase quotas/billing limits | Service interruption or unexpected cost. | Monitor usage, configure budget alerts where available, paginate queries and limit media sizes. |
| Project scope exceeds eight weeks | Core product remains unfinished. | Must/Should/Could prioritization and strict deferral of advanced features. |
| No real NGO partner is available | Cannot validate real operations. | Use labelled demo data; conduct interviews/usability tests if possible; do not claim real partnerships. |
| Sensitive documents exposed | Trust and privacy harm. | Private Storage paths, strict rules, limited admin access and no public URLs. |

## 17. Future Enhancements (Not Version 2.0 Commitments)

- Map-based discovery and distance estimation.
- Separate volunteer accounts and assignment workflows.
- NGO branches and multi-location collection.
- Advanced matching based on service area, food type and capacity.
- Route planning and transport coordination.
- Urdu localization and additional languages.
- Advanced analytics and public impact reporting.
- Partner integrations with food banks, retailers and community organizations.
- Cold-chain sensor integration and temperature evidence where operationally justified.

## 18. Deliverables

- Flutter Android application source code.
- Firebase project configuration instructions (without committing secrets).
- Firestore collection/data model documentation.
- Firestore and Storage Security Rules.
- Cloud Functions source code and deployment instructions.
- Firebase Auth, Firestore, Storage and FCM integration.
- Seed/demo data clearly labelled as fictional where applicable.
- Use-case, activity, sequence and data-model diagrams.
- Test plan, test cases and test evidence.
- README with setup, environment configuration, emulator and deployment instructions.
- Updated SRS Version 2.0 and final project demonstration.

## 19. Glossary

| Term | Definition |
|---|---|
| Donor | Person or organization offering surplus food. |
| NGO | Charitable organization that receives and distributes donated food. |
| Safe-use deadline | Donor-provided time after which the listing is no longer eligible for new requests; not a software certification of safety. |
| Pickup request | An NGO's request to collect a stated quantity of a donation. |
| Reservation | Quantity temporarily or actively allocated to an approved pickup request. |
| Divisible donation | Donation whose quantity may be allocated across multiple approved requests. |
| Cloud Function | Trusted server-side code running in the Firebase environment. |
| Firestore Security Rules | Rules that control client access to Firestore documents. |
| FCM | Firebase Cloud Messaging, used for push notifications. |
| Audit log | Record of important actions, actors, timestamps and reasons. |

## Appendix A — Requirement Traceability Summary

| Original SRS area | Version 2.0 treatment |
|---|---|
| FR-01 to FR-05 Authentication/accounts | Preserved and expanded with email verification, reset, trusted roles and suspension. |
| FR-06 to FR-11 Donor requirements | Preserved and expanded with food information, divisibility, images, pickup coordination and history. |
| FR-12 to FR-18 NGO requirements | Preserved and expanded with verified-only requests, better filters, quantity and exception workflows. |
| FR-19 to FR-21 Deadline prioritization | Preserved; clarifies that deadline ranking is not food-safety certification. |
| FR-22 to FR-25 Request/status rules | Preserved and expanded with atomic allocation, separate states, audit events and server validation. |
| FR-26 to FR-28 Admin/general screens | Expanded with NGO verification, moderation, complaints, audit and impact overview. |
| Original NFR-01 to NFR-10 | Preserved and expanded with Firebase rules, auditability, accessibility, retention, backup and recovery. |
| Node.js/Express + MySQL architecture | Replaced by the user's confirmed Firebase backend: Auth, Firestore, Storage, Cloud Functions and FCM. |

## Appendix B — Decisions to Confirm Before Implementation

- Confirm the exact pilot city/area and whether the team has access to real donor/NGO testers.
- Confirm the food categories to support in the pilot and the required category-specific fields.
- Confirm whether pickup-code confirmation will be implemented in the academic release or remain a Should requirement.
- Confirm the reservation policy for pending requests and the exact expiry/cancellation cutoffs.
- Confirm Firebase project environment separation, billing plan, backup approach and deployment owner.
- Confirm the administrator account provisioning process and who is authorized to approve NGOs.
- Confirm the local food handling guidance and legal obligations applicable to the pilot.

## Conclusion

FoodLink Version 2.0 remains a focused food donation coordination mobile application. It strengthens the original donor-to-NGO workflow with practical controls for food information, NGO trust, quantity allocation, pickup reliability, notifications, distribution outcomes and administrative accountability. The Firebase architecture places critical authorization and business rules in trusted backend services rather than relying on the mobile client. The balanced scope is intended to be achievable as an academic project while establishing a credible foundation for a controlled local pilot. FoodLink does not certify food safety and must operate alongside applicable food-handling rules and human judgment.
