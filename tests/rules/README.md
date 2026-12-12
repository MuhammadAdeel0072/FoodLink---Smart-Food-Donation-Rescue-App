> **Spark academic-demo scope (2026-12-12):** Firestore rules tests are current. Storage-rules tests cover the optional Blaze-gated `storage.rules` only — not deployed; demo images are base64 in Firestore `donationImages`. Admin is document-based; no custom claims are required for Firestore.

# FoodLink security-rules tests (Firebase Emulator Suite)

Emulator tests for the Phase 8 hardened `firestore.rules` and
`storage.rules` at the repo root. They run **only** against the
local emulators with the fake project id `demo-foodlink` — the
`demo-` prefix makes the Firebase CLI refuse to talk to any real
project, so no production data can be read or written. Never
change the project id to the real one, and never deploy rules
from a test run.

These tests were written and syntax-checked (`node --check`) in
the Linux VM, where they **cannot run** (no Firebase CLI, no
Java). They must be run on the owner's Windows machine before
the Phase 8 rules are deployed.

## What is covered

- `firestore.test.js` — guest reads incl. nonexistent private
  docs (no existence oracle), trusted-field self-promotion
  (role / accountStatus / emailVerified / NGO self-verify),
  donation create eligibility and `imageRefs` validation,
  donation + `donationPrivate` read model (owner / Admin claim+doc
  / verified NGO open / active lock / released lock), pickup
  request create eligibility (verified NGO + verified email,
  self-request, whole-lot non-divisible, proposed-time window,
  duplicate lock), early lock release, pickup-code privacy and
  attempt cap (+1, max 5, scheduled only, no rotation/reset),
  System/event impersonation, notification spam, Admin
  monitoring-only limits, Admin moderation preconditions
  (hide/restore/remove/expire), distribution records
  (create-only, must match delivered request), server-only
  `auditLogs` / `ngoVerifications`, delete denied everywhere.
- `workflow.test.js` — full legitimate batches end to end
  (request create → approve with allocation+marker+counters →
  confirm with private docs → code attempt → collect via code →
  deliver with lock/marker/allocation cleanup; these also probe
  Firestore document-access-call limits), donor handover
  fallback, forged handover, standalone counter forgery (a
  workflow write must name the causing request with the exact
  delta), terminal transitions omitting lock/marker/allocation
  cleanup, dispute open / Admin close.
- `storage.test.js` — owner active-Donor JPEG/PNG ≤ 5 MB upload;
  wrong type, oversize, empty, extension mismatch, custom
  metadata and download-token metadata denied; NGO/Admin/
  suspended/other-donor/nonexistent/non-open uploads denied;
  read model (owner/Admin/verified-NGO-claims open-or-active-lock,
  referenced images only, orphan denied, released lock denied,
  unverified/suspended/wrong-role/missing claims denied,
  stale-claim photo-read lag pinned);
  NGO list denied, owner/Admin list allowed; delete only by the
  owner in draft/available/cancelled.

Trusted seed data (roles, account status, NGO verification,
counters, locks, markers) is written with
`withSecurityRulesDisabled` in `helpers.js`, mirroring trusted
logic. Contexts carry the full mirrored claims triple
(`{role, accountStatus, verificationStatus}`, DEC-10) matching
their seeded documents, except named mismatch actors.
`storage.rules` authorises verified-NGO photo reads from claims
alone (production 2-document limit); the Admin storage path and
all of `firestore.rules` additionally require the trusted
documents.

## Prerequisites (Windows)

1. **Java 17 or newer** (the Firestore emulator is a Java jar).
   Install a JDK 17+ (e.g. Eclipse Temurin) and confirm:
   `java -version`
2. **Node.js 20 or newer**: `node --version`
3. **Firebase CLI**: `npm install -g firebase-tools`, then
   `firebase --version`. No `firebase login` is needed for
   emulator tests with a `demo-` project.

## Run (PowerShell, from the repo root)

```powershell
cd tests\rules
npm install
firebase emulators:exec --only firestore,storage --project demo-foodlink "npm test"
```

The first run downloads the emulator jars (needs network once).
Both emulators must run together: `storage.rules` cross-reads
Firestore (`users`, `donations`, locks), so
running storage alone will fail those checks. Emulator ports
come from `firebase.json` (Firestore 8080, Storage 9199); the
rules file paths there are unchanged.

Run a single suite the same way, e.g.:

```powershell
firebase emulators:exec --only firestore,storage --project demo-foodlink "node --test storage.test.js"
firebase emulators:exec --only firestore,storage --project demo-foodlink "node --test firestore.test.js"
firebase emulators:exec --only firestore,storage --project demo-foodlink "node --test workflow.test.js"
```

Equivalent from the repo root without changing directory:

```powershell
firebase emulators:exec --only firestore,storage --project demo-foodlink "npm --prefix tests/rules test"
```

## Troubleshooting

- **`java` not found / emulator exits immediately** — Java 17+
  is not installed or not on `PATH`; reopen PowerShell after
  installing.
- **Port 8080/9199 already in use** — stop the other emulator
  instance, or change the ports under `emulators` in
  `firebase.json` (the tests read `FIRESTORE_EMULATOR_HOST` /
  `FIREBASE_STORAGE_EMULATOR_HOST`, which `emulators:exec` sets,
  so they follow the configured ports automatically).
- **A full-workflow batch test fails with PERMISSION_DENIED** —
  that is a real signal, not flakiness: either a rule branch
  rejects the legitimate batch, or the batch exceeds Firestore's
  document-access-call limits. Capture the failing test name and
  the emulator log before changing any rule.
- **Do not "fix" failures by loosening rules in the emulator
  UI/console.** `firestore.rules` / `storage.rules` in the repo
  are the source of truth; the tests load them directly.

## Not covered (cannot be expressed / verified here)

- Document-access-call limits are only probed indirectly by the
  full legitimate batches passing.
- Another user's Auth `email_verified` at donor approval (rules
  can only see the trusted mirror field; Functions cover this).
- Counter derivation summed over all allocations (rules check
  the exact per-request delta only).
- Free-text event/notification content leaking private data
  (length-capped and private keys forbidden, content unprovable).
- The ≤5 images-per-donation count in Storage rules (app /
  repository enforced; `imageRefs` length is rule-checked).
- Download-token URLs minted outside the rules, trusted
  Functions behaviour, and anything requiring deployment.
