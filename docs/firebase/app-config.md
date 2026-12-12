# FoodLink — App Config: Dynamic Donor Types (Phase 3)

> Spark academic-demo scope: no Blaze, no Cloud Functions. The
> config below is one Firestore document written by an Admin
> client under `firestore.rules`, exactly like the other Admin
> decisions (suspend / NGO verification).

## Schema — `appConfig/donorTypes`

The only document in `appConfig` today:

```json
{
  "categories": [
    { "name": "Household",   "active": true, "sortOrder": 0 },
    { "name": "Restaurant",  "active": true, "sortOrder": 1 },
    { "name": "Bakery",      "active": true, "sortOrder": 2 },
    { "name": "Supermarket", "active": true, "sortOrder": 3 }
  ],
  "updatedAt": "<server timestamp>",
  "updatedBy": "<admin uid>"
}
```

| Field | Notes |
|---|---|
| `categories` | List, at most 12 entries (Firestore 1000-expression rules cap). Each entry has exactly `name` (string, 1–50 chars), `active` (bool), `sortOrder` (number, 0–1000; the manager rewrites it to list position on save). |
| `updatedAt` | Server timestamp (`FieldValue.serverTimestamp()`), rule-checked `== request.time`. |
| `updatedBy` | The writing Admin's uid, rule-checked `== request.auth.uid`. |

No other keys are accepted (rules `hasOnly`/`hasAll`), and no other
`appConfig` document is readable or writable by clients.

## Rules (`firestore.rules`, `match /appConfig/{docId}`)

- **Read:** `get` only, only when `docId == 'donorTypes'`, for
  anyone including signed-out visitors — Donor registration is
  pre-auth and the category list is not sensitive. `list` is
  denied; every other `appConfig` document is denied. This is the
  only publicly readable document in the database.
- **Create/update:** active, email-verified Admin document only
  (`isAdmin()`), exact shape validation as above. The
  per-category check is unrolled for indices 0–29 inside the match
  block (rules have no list iteration; size guards short-circuit),
  keeping database-scope functions at 29 (≤30 production limit).
- **Delete:** Admin only. The app never deletes it; deleting
  returns the app to the built-in defaults below.

## `users/{uid}.donorType`

Still a plain string, no longer an enum:

- **Donor:** 1–50 chars — a configured category name, or the
  donor's own free text when they pick **Other** at registration /
  profile edit (stored as entered, trimmed; the word "Other"
  itself is never stored by the app).
- **NGO / Admin:** `''`.
- Role immutability and every other `users` rule are unchanged.

Consequences: deactivating, renaming or removing a category never
rewrites an account. A donor whose stored type is inactive,
renamed away, removed or custom keeps the value; Edit Profile
shows it selected as **Other** with the text preserved.

## Client behaviour

- `DonorTypeConfigRepository`
  (`lib/repositories/donor_type_config_repository.dart`) loads the
  document; `DonorState` caches it (`donorTypeConfig`,
  `loadDonorTypeConfig()`).
- **Absent document** → built-in defaults (Household, Restaurant,
  Bakery, Supermarket), `exists == false`. Registration works
  before any Admin seeds the list.
- **Unreadable document** (offline/rules) → same defaults flagged
  `isFallback`; registration still works, and the Admin manager
  shows a retry instead of offering to seed over a list it failed
  to read.
- **Malformed document** → defaults with `exists == true` (the
  manager can save a corrected list over it). Individual malformed
  category entries are skipped; names are de-duplicated
  case-insensitively; display order is `sortOrder`, then name.
- Registration and Edit Profile show active categories as chips
  (sorted) plus an always-available **Other** chip with a
  validated free-text field (1–50 chars after trimming).

## Admin manager (Admin More → Management → Donor Types)

- If the document is absent: **Create default categories** seeds
  the four defaults.
- Add, rename, activate/deactivate (switch), reorder (up/down),
  remove. Every change saves immediately: the config document and
  an append-only `auditLogs` entry
  (`{actorUid, action, targetId: 'donorTypes', details, createdAt}`,
  actions `donorTypesSeeded`, `donorTypeCategoryAdded/Renamed/
  Activated/Deactivated/Removed`, `donorTypeCategoriesReordered`)
  in one batch.
- **Remove is blocked while any `users` document references the
  name** (`where donorType == name, limit 1`); the message tells
  the Admin to deactivate instead. Rename likewise does not touch
  accounts carrying the old name.
- "Other" cannot be added as a category name (it is always
  offered); duplicate names (case-insensitive) are refused
  client-side. Rules bound count/lengths server-side but cannot
  express uniqueness — the manager is the only writer, so this is
  accepted.
- Non-Admin sessions see a locked screen; rules enforce the write
  boundary regardless.

## Tests

- `test/donor_types_test.dart` — config parsing/fallback,
  repository (fake Firestore + in-memory), registration dynamic
  list + Other, edit-profile custom preservation, Admin manager
  seed/add/deactivate/remove-blocked/remove/reorder.
- `test/firestore_rules_test.dart` — static shape invariants for
  the `appConfig` match and the bounded `donorType`.
- `tests/rules/firestore.test.js` — emulator: public get of
  `donorTypes`, list/other-doc denial, non-admin and unverified
  Admin write denial, Admin create/update/delete, malformed-shape
  denial, custom/overlong `donorType` on registration and profile
  update.
