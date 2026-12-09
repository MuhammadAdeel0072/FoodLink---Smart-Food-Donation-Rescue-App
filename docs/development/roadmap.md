# FoodLink — Development Roadmap

Based on SRS v2.0 §15 (8-week balanced plan) and §15.1 scope control, adjusted to the
audited state of the code (2026-12-10). SRS stages 1–3 (requirements, Flutter
foundation, core donation workflow UI) are largely done **as an in-memory prototype**.
The remaining work is mostly SRS stages 4–8.

Each phase ends with: analyzer clean, tests green, traceability matrix updated, and the
user's review before any commit.

| Phase | Goal | Main requirements | Blocked by |
|---|---|---|---|
| **P0** Claude Code setup | CLAUDE.md, skills, agents, settings, docs | NFR-15 (partial) | — (this phase; awaiting review) |
| **P1** Requirements reconciliation | Decide Appendix B + audit decisions; agree the target data model and status enums; plan the `DonorState` split/async migration | FR-38, §9 | DEC-01…DEC-19 (as relevant) |
| **P2** Firebase foundation | Emulator setup, Firebase Auth (register/login/logout, email verification, reset), server-controlled roles, `users`/`ngoProfiles`, deny-by-default rules + rules tests, async repository seam | FR-01…FR-09, FR-20, NFR-02, TC-01, TC-02, TC-17, TC-22 | DEC-05, DEC-06, DEC-09, DEC-10, DEC-13, DEC-18 |
| **P3** Donation domain on Firestore | Expanded donation model (divisible, food info, declaration), private pickup doc, photos in Storage, browse queries + indexes + pagination | FR-10…FR-15, FR-26…FR-29, FR-71, TC-04…TC-06, TC-18 | DEC-02, DEC-07, DEC-12, DEC-19 |
| **P4** Trusted workflows | Functions: submit/decide/cancel requests, allocations in transactions, state machines, pickupEvents + auditLogs, idempotency | FR-16, FR-17, FR-24, FR-30…FR-32, FR-34…FR-41, BR-04…BR-09, BR-16, TC-03, TC-07…TC-10, TC-21 | DEC-04, DEC-12 |
| **P5** Pickup coordination and outcomes | Scheduling/reschedule, approved cancellation, collection qty (+ code), rejection at collection, no-show, distribution records, scheduled expiry | FR-18, FR-33, FR-42…FR-53, TC-11…TC-15, TC-23 | DEC-03, DEC-04 |
| **P6** Notifications | In-app notification docs + screen, mark read, FCM tokens + sends, failure isolation | FR-55…FR-59, TC-16 | — |
| **P7** Admin governance | NGO verification queue + document review, account status with reasons, listing moderation (Under Review), complaints, audit viewer, impact overview | FR-21…FR-25, FR-60…FR-69, TC-19, TC-20, (TC-24 Could) | DEC-06, DEC-15 |
| **P8** Hardening and release | App Check, rate limiting, accessibility pass, string centralisation, README/setup/deploy docs, backup/retention docs, device testing, demo data | NFR-01…NFR-15, §14.1 | DEC-05, DEC-15 |

## Scope control (SRS §15.1)

If time runs short, keep: authentication and roles, donation creation, NGO verification,
request approval, atomic allocation, pickup outcome, privacy rules and core testing.
Simplify or defer: reviews (FR-63), advanced complaints, push polish, maps,
multi-branch, advanced analytics. **Never** drop server-side authorization or quantity
integrity.

## Recommended next step

Start **P1**: the user reviews this setup and decides at least DEC-05, DEC-06, DEC-08,
DEC-09, DEC-10, DEC-11, DEC-12 and DEC-13. Then the `flutter-architect` and
`firebase-engineer` agents produce a concrete P2 design for approval.
