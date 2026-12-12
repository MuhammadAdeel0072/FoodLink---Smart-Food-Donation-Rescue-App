# FoodLink — Security & Privacy Strategy

> **Superseded in part (2026-12-12 Spark scope decision).**
> FoodLink is a university semester project / academic demo on the
> free Spark plan: no Blaze, no Cloud Functions deployment, no
> Storage bucket, no custom claims. Where this document describes
> Blaze/Functions/claims/Storage as required or pending deployment,
> it is historical. Current design and status:
> `final-report.md` (READY FOR ACADEMIC DEMO SETUP).


SRS: §3.1 authorization principles, §8.3 architecture/security rules, §13 security,
privacy and abuse prevention, NFR-02/03/04/09/10/14, BR-04/08/15/16/18,
TC-02/03/06/09/17/18/21. Working checklist: `.claude/skills/firebase-security/SKILL.md`.

## 1. Principles

1. **Server-enforced authorization.** The UI only hides things. Rules and Cloud
   Functions decide.
2. **Deny by default.** Every collection and Storage path is closed until a rule opens
   it, with tests.
3. **Least privilege, least data.** Collect only what pickup coordination needs. Keep
   private data in separate restricted documents.
4. **Trusted transitions.** Status, quantity, role and verification change only inside
   Cloud Functions transactions that also write audit records.
5. **Defence in depth.** Rules + Functions validation + App Check + rate limiting +
   idempotency.

## 2. Assets and who may access them

| Asset | Access |
|---|---|
| Role, account status, NGO verification state | Read: owner + admin. Write: server only |
| Public donation listing fields | Verified active NGOs (eligible listings), owner donor, admin |
| Exact pickup address, pickup instructions, private phone | Owner donor; the NGO with an active approved request; admin |
| NGO verification documents | Submitting NGO + admin; never public URLs |
| Pickup requests, allocations, events | Participants + admin; events and audit are append-only |
| Notifications | Recipient only; contain no private data |
| Audit logs | Admin read; server write; immutable |
| Beneficiary data | Aggregate counts only, never identities |

## 3. Identity and roles

- Firebase Auth email/password. Email verification is required before restricted
  actions (which ones exactly is to be confirmed with the team; SRS §13.1 says "where
  appropriate").
- Registration may create only Donor or NGO. NGOs start unverified (Draft/Pending
  Review).
- Admins are created only through an owner-run trusted process (DEC-06). The source of
  role truth is DEC-10.
- Suspension sets `accountStatus`, and optionally disables the Auth user and revokes
  refresh tokens. Every function re-checks status.

## 4. Controls by threat

| Threat | Control | Test |
|---|---|---|
| Self-promotion to Admin / Verified | Server-only fields; rules block writes; claims set by Admin SDK only | TC-02 |
| Unverified/suspended NGO requests | `submitPickupRequest` checks verification + status | TC-03 |
| Over-allocation race | Transaction re-reads donation + allocations; BR-06/07/08 | TC-09, TC-10 |
| Address leakage | Private doc readable only by approved parties; not in listings, notifications or logs | TC-06 |
| Cross-user edits | Ownership checks in rules + functions | TC-17 |
| Malicious upload | Storage rules: path ownership, content type, size; function re-validates | TC-18 |
| Duplicate submissions | Idempotency key / duplicate check | TC-21 |
| History tampering | Append-only `pickupEvents`, `auditLogs`; corrections are new records | TC-20 |
| Notification side-channel | Generic text, no PII; FCM failure isolated | TC-16 |
| Abusive patterns | Record repeated cancellations/no-shows for admin review; no automatic penalties (§13.3) | — |
| Unauthorized clients | App Check | — |

## 5. Secrets management

- The Flutter app contains only public Firebase client config. Its commit policy is
  DEC-13.
- No service-account keys anywhere in the repo. Functions use runtime service identity
  and Secret Manager (`defineSecret`).
- `.gitignore` covers `.env*`, service-account JSON, keystores, `key.properties`,
  Functions local secrets and emulator logs. `.claude/settings.json` denies Claude from
  reading those paths.
- **Known prototype issue:** plain-text demo passwords in
  `lib/repositories/local_auth_repository.dart` and `docs/ADMIN_IMPLEMENTATION.md`. Remove
  them when Firebase Auth replaces the local repository (DEC-18).

## 6. Verification

- Rules unit tests (`@firebase/rules-unit-testing`) for each collection × {unauthenticated,
  wrong role, wrong owner, suspended, unverified NGO, valid actor} × {read, create,
  update server-only field, delete}.
- Functions tests for each forbidden transition and for concurrency.
- Manual inspection of notification payloads and API responses for private data (NFR-03).
- Run the `security-reviewer` agent on every change to rules, auth, functions or
  uploads.
