# FoodLink — Smart Food Donation Rescue App

A Flutter + Firebase food-donation app connecting **Donors**,
**NGOs** and **Admins** (plus a signed-out **Guest** surface):
donors list surplus food with photos, verified NGOs request
pickups, donors approve and coordinate collection with a one-time
pickup code, NGOs record distribution, and Admins verify NGOs,
moderate listings and monitor the workflow.

## Scope

University semester project / **academic demonstration only**
(owner decision 2026-12-12). Firebase runs on the **free Spark
plan** — no Blaze billing, no Cloud Functions deployment, no
Storage bucket. Registration, roles, NGO verification, suspension,
expiry, photos (base64 in Firestore) and in-app notifications are
all implemented client-side under Firestore security rules.
Blaze-gated features (push sending, scheduled jobs, Storage) are
documented with their free alternatives in
[`docs/firebase/final-report.md`](docs/firebase/final-report.md);
`functions/` and `storage.rules` are optional future paths, not
deployed and not required.

- Demo project: `foodlink-donor-app-2026`
- Dev project: `foodlink-donor-app-dev-2026`
- Emulator Suite project: `demo-foodlink`

Demo setup (Console Email/Password, Firestore in `asia-south1`,
deploy rules + indexes, manual Admin document) is the checklist in
`docs/firebase/final-report.md` §4; Admin provisioning details are
in `docs/firebase/admin-provisioning.md`. Decisions live in
`docs/requirements/decision-register.md`; the SRS v2.0 is in
`docs/requirements/`.

## Run

```sh
flutter pub get
flutter run
```

## Check

```sh
flutter analyze
flutter test
```

Rules tests (Emulator Suite, fake `demo-foodlink` project only):

```powershell
cd tests\rules
npm install
firebase emulators:exec --only firestore --project demo-foodlink "npm test"
```
