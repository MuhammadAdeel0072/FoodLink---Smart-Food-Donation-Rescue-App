---
name: foodlink-srs
description: Trace FoodLink work against SRS Version 2.0. Use before implementing, reviewing or planning any FoodLink feature, when asked which requirement covers something, when writing requirement IDs into code, tests or docs, or when assessing requirement gaps and the traceability matrix.
---

# FoodLink SRS v2.0 traceability

The authoritative requirements are in `docs/requirements/FoodLink_SRS_Version_2.0.docx`.
**For reading, use `docs/requirements/FoodLink_SRS_Version_2.0.md`.** It is a verbatim
Markdown conversion verified against the .docx on 2026-12-10: identical 7,244-word
sequence, all 65 headings, 29 tables / 292 rows, and every FR/NFR/BR/TC ID. Grep it for
IDs. If the .docx changes, the .md must be regenerated and re-verified, never hand-edited.
The working index of every requirement and its implementation status is
`docs/requirements/traceability-matrix.md`. Open decisions are in
`docs/requirements/decision-register.md`.

## 1. Cross-checking the .docx directly (when the .md may be stale)

Extract it to the **session scratchpad**, never into the repo. Run Python with `-I`:

```python
# save as <scratchpad>/srs2txt.py ; run: python -I <scratchpad>/srs2txt.py docs/requirements/FoodLink_SRS_Version_2.0.docx <scratchpad>/srs.txt
import sys, zipfile
from xml.etree import ElementTree as ET
W='{http://schemas.openxmlformats.org/wordprocessingml/2006/main}'
body=ET.fromstring(zipfile.ZipFile(sys.argv[1]).read('word/document.xml')).find(W+'body')
txt=lambda e:''.join(n.text or '' for n in e.iter(W+'t'))
out=[]
for el in body:
    if el.tag==W+'p' and txt(el).strip(): out.append(txt(el))
    elif el.tag==W+'tbl':
        for tr in el.iter(W+'tr'):
            out.append(' | '.join(' / '.join(txt(p) for p in tc.iter(W+'p') if txt(p).strip()) for tc in tr.findall(W+'tc')))
open(sys.argv[2],'w',encoding='utf-8').write('\n'.join(out))
```

Then grep the text for the IDs you need. If extraction fails or the text looks
incomplete, **stop and tell the user**. Never fill gaps from memory.

## 2. SRS map

| § | Content | IDs |
|---|---|---|
| 1–2 | Purpose, objectives, success measures, in/out of scope, safety disclaimer, pilot constraints | — |
| 3 | Actors and authorization principles | — |
| 4.2 | Business rules | BR-01…BR-18 |
| 5.1 | Auth and accounts | FR-01…FR-09 |
| 5.2 | Donor profile and donations | FR-10…FR-19 |
| 5.3 | NGO verification | FR-20…FR-25 |
| 5.4 | Discovery and pickup requests | FR-26…FR-33 |
| 5.5 | Reservation, allocation, status | FR-34…FR-41 |
| 5.6 | Pickup coordination and exceptions | FR-42…FR-49 |
| 5.7 | Distribution and impact | FR-50…FR-54 |
| 5.8 | Notifications | FR-55…FR-59 |
| 5.9 | Complaints, moderation, reviews | FR-60…FR-63 |
| 5.10 | Administration | FR-64…FR-69 |
| 5.11 | Guest and general info | FR-70…FR-72 |
| 6 | End-to-end workflow, request statuses §6.2, donation statuses §6.3, cancellation/expiry/dispute §6.4 | — |
| 7 | Non-functional | NFR-01…NFR-15 |
| 8 | Firebase stack, logical layers, architecture and security rules | — |
| 9 | Firestore logical data model + modelling notes | — |
| 10 | Cloud Functions operations | — |
| 11 | UI/UX principles and screen inventory per role | — |
| 12 | Firebase access contract (operation → caller → result) | — |
| 13 | Security, privacy, abuse prevention | — |
| 14 | Test cases and release acceptance | TC-01…TC-24 |
| 15 | 8-week plan, scope control §15.1 | — |
| 16–19 | Risks, future (NOT v2.0), deliverables, glossary | — |
| App. A | v1 → v2 area mapping | — |
| App. B | Decisions to confirm | DEC-01…DEC-07 in the decision register |

Priorities: **Must** = core release. **Should** = may be simplified if time is short.
**Could** = optional, and must not delay core work. §15.1 says server-side authorization
and quantity integrity are never traded away.

## 3. Workflow: before implementing a feature

1. List every FR/BR/NFR/TC the feature touches. Follow cross-links. For example,
   "approve request" touches FR-17, FR-35–FR-39, FR-41, BR-06–BR-08, BR-16, TC-08–TC-10.
2. Read those SRS rows **verbatim** from the extracted text.
3. Check the decision register. If anything depends on a PENDING decision, ask the user
   before going further.
4. Check §2.2 Out of Scope (no GPS tracking, volunteers, payments, chat, AI matching,
   and so on). Refuse scope creep politely and point to the section.
5. Write acceptance criteria straight from the requirement and its TC.
6. After implementing, update the row in `traceability-matrix.md`: Status, Evidence
   (file path, test name) and Notes.

## 4. Workflow: gap analysis

For each requirement row, classify the code as:
- **Implemented** — meets the requirement, including server-side enforcement where the
  SRS requires it.
- **Partial (prototype)** — the UI or client-side rule exists but is not backend-enforced
  or is missing fields. Most of today's code is in this state.
- **Missing** — nothing exists.
- **Conflicts** — the code contradicts the requirement. Example: a status enum that
  differs from §6.2/§6.3.

Evidence must be a real path or test name that you have verified with Grep or Read.

## 5. Rules

- Cite v2.0 IDs. Code comments today cite v1.0 IDs. Use the mapping table in the
  traceability matrix §5, and never assume a v1 number means the same thing in v2.
- Don't paraphrase a Must into a weaker form.
- Don't treat §17 Future Enhancements as requirements.
- Never edit the .docx. Requirement changes are the user's decision.
