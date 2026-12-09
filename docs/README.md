# FoodLink documentation

| Area | Document | Purpose |
|---|---|---|
| Requirements | [requirements/FoodLink_SRS_Version_2.0.docx](requirements/FoodLink_SRS_Version_2.0.docx) | **Authoritative SRS v2.0** (do not edit) |
| | [requirements/FoodLink_SRS_Version_2.0.md](requirements/FoodLink_SRS_Version_2.0.md) | Verbatim Markdown copy of the SRS for reading/grepping (verified against the .docx; the .docx wins on any conflict) |
| | [requirements/traceability-matrix.md](requirements/traceability-matrix.md) | FR/NFR/BR status, evidence, status-model gap, v1→v2 ID map |
| | [requirements/decision-register.md](requirements/decision-register.md) | Open decisions (SRS Appendix B + audit), all PENDING USER DECISION |
| Architecture | [architecture/architecture-overview.md](architecture/architecture-overview.md) | Current prototype vs target Firebase architecture |
| Firebase | [firebase/firebase-implementation-plan.md](firebase/firebase-implementation-plan.md) | Environments, data model, Cloud Functions, Storage, FCM, App Check |
| | [firebase/security-strategy.md](firebase/security-strategy.md) | Authorization, privacy, threat controls, secrets |
| Testing | [testing/testing-strategy.md](testing/testing-strategy.md) | Baseline, test levels, TC-01…TC-24 plan, evidence log |
| Development | [development/roadmap.md](development/roadmap.md) | Phases P0–P8 and scope control |
| Module reports | [ADMIN_IMPLEMENTATION.md](ADMIN_IMPLEMENTATION.md) | Historical Phase 1 admin module report (references SRS v1.0 IDs) |

Claude Code configuration: [`../CLAUDE.md`](../CLAUDE.md), `../.claude/skills/`,
`../.claude/agents/`, `../.claude/settings.json`.
