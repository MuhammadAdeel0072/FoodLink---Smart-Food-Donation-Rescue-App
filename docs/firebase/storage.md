# FoodLink — Donation Photos on Spark (base64 in Firestore)

Status (2026-12-12 Spark scope): **donation photos are stored as
base64 in Firestore. There is no Storage bucket in the demo.**
Creating a Firebase Storage bucket requires the Blaze plan on
these projects, and the owner decision is Spark-only, no billing —
so the Phase 7 Storage design below is kept as an optional future
path only. `storage.rules` stays in the repo, **optional and not
deployed**; do not deploy it and do not create a bucket for the
academic demo (`foodlink-donor-app-2026`).

## Current design: `donationImages/{donationId}`

One document per donation, fixed slots, exactly these keys
(enforced by `firestore.rules`):

| Field | Value |
|---|---|
| `donorUid` | The donation owner's UID (must equal the donation's `donorUid`) |
| `count` | Integer 0–5, equals the number of non-empty slots |
| `data1`…`data5` | Base64 image data, `''` when empty, **each ≤ 240,000 chars** (≈ 180 KB decoded) |
| `type1`…`type5` | `'image/jpeg'` or `'image/png'`, `''` exactly when the slot is empty |
| `updatedAt` | Server timestamp |

- Slots fill **contiguously from `data1`** (no gaps).
- The donation document references filled slots in `imageRefs` as
  `donationImages/{donationId}/imageN` (N = 1–5) — never URLs,
  never binaries on the donation itself.
- **App-side caps:** at most 5 photos per donation and at most
  **900,000 base64 chars in total** per donation; the picker
  compresses each photo to **1280 px / quality 70** before
  encoding, so typical photos fit well under the per-slot cap.
  JPEG/PNG only (DEC-19 types; the DEC-19 5 MB Storage size limit
  is superseded by these much smaller Spark caps).
- **Writes:** the active Donor owner only, and the donation must
  exist (after-state, so donation + images can be one batch) with
  `donorUid` = caller. Delete: owner only.
- **Reads mirror donation reads:** the owner, an Admin
  (`users/{uid}` role `Admin` + `active`), or a verified active
  NGO while the listing is open or while it holds an active pickup
  lock. A released lock grants nothing. Guests read nothing.
- No download URLs exist anywhere in this design, so there is no
  bearer-token link that could bypass the rules.

### Why this is acceptable for the demo (and its limits)

Base64 inflates bytes by ~33%, counts against the 1 MiB Firestore
document limit (hence the slot/total caps: 5 × 240,000 would exceed
it, so the 900,000-char app cap binds first) and against Spark
read/write quotas, and every image read is a document read. That
is fine for a semester demonstration with a handful of listings;
it is not a production media design. Original/full-resolution
photos are not retained — only the compressed 1280 px version.

## Optional future path: Firebase Storage (Blaze, not deployed)

The Phase 7/8 design is preserved in the repo for if the project
ever leaves the academic-demo scope and the owner explicitly
approves Blaze:

- Layout `donations/{donorUid}/{donationId}/images/{imageId}.jpg|png`
  plus deny catch-all in `storage.rules` (deny-by-default, active
  trusted Donor writes, DEC-19 JPEG/PNG ≤ 5 MB, extension/type
  binding, custom metadata and download tokens denied, referenced-
  image reads only, NGO list denied).
- That design authorises verified-NGO reads from mirrored custom
  claims to fit the production Storage limit of 2 unique Firestore
  documents per evaluation, with a ~1 h photo-only revocation lag
  and a claims-backfill-before-deploy requirement. **None of that
  applies to the Spark demo**: there are no claims, no bucket, and
  no storage rules deployed. The full Phase 7/8 analysis remains
  in git history (`storage.md` before 2026-12-12) and
  `security-audit.md`.
- Adopting it later would also mean migrating `donationImages`
  base64 slots to bucket objects and changing `imageRefs` back to
  storage paths — a deliberate future project, not a deploy toggle.

## Owner actions

None for the demo. In particular: do not create a Storage bucket,
do not deploy `storage.rules`
(`firebase deploy --only storage …`), and do not enable Blaze for
photos. Demo setup is only Auth + Firestore rules/indexes + the
manual Admin document — see `final-report.md` §4.
