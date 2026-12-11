# FoodLink — Firebase Storage: donation photos (Phase 7)

Status: **implemented in code, not deployed.** `storage.rules` is in
the repo and wired in `firebase.json`; deploying it is owner-only
and has not been done. No Blaze billing, no Console changes.
Production project `foodlink-donor-app-2026`, development project
`foodlink-donor-app-dev-2026` (`.firebaserc` aliases `prod`/`dev`,
with `default` = dev so a bare deploy never targets production).
Deploy to dev first, verify, then prod naming the project
explicitly. **Backfill existing accounts' custom claims before
deploying these rules** (see "Claims model" below).

## Layout

```
donations/{donorUid}/{donationId}/images/{imageId}.jpg|png
```

The implementation plan §5 sketched `donations/{donationId}/images/…`;
the donor UID segment was added so `storage.rules` can prove
ownership from the path alone, with no cross-service Firestore read
on every write.

The donation document's `imageRefs` holds these storage **paths**,
never image binaries and never download URLs: a download URL carries
a token that bypasses Storage rules for anyone holding it (Phase 8
finding). Display downloads the bytes through the image store
(`getData`, 5 MB cap) under the viewer's own auth, so the rules
read model applies on every display and no bearer URL exists.
Uploads strip JPEG APP1 (EXIF/XMP) segments and PNG eXIf chunks
so geotagged photos cannot leak the exact pickup location.

## Limits (DEC-19)

JPEG or PNG only, at most 5 MB each, at most 5 photos per donation.

Enforced in three places:

1. Picking (`validateAttachment`): content type sniffed from the
   file's first bytes, size, extension agreement, count.
2. The image store (`validateDonationImageUpload`): ownership
   (`actorUid == donorUid`), type, size, sniffed-type match, count —
   all before any bytes move.
3. `storage.rules` (Phase 8): active trusted Donor only, own
   donation in `draft`/`available` for create/update
   (`cancelled` also allowed for delete cleanup), extension must
   match content type, custom metadata and download tokens
   denied, ≤5 MB. The count limit cannot be expressed in
   Storage rules; it is enforced by (1) and (2), by the ≤5
   `imageRefs` bound in `firestore.rules`, and by trusted logic
   after Functions deploy.

## Read model

Mirrors the Firestore donation read model (Phase 8 audit aligned
the pair): the active owner, an admin (mirrored claim **and**
active Admin document), or a verified active NGO while the listing
is open or while it holds an **active** pickup lock. Admin/NGO
reads are bound to an image actually referenced by the donation's
`imageRefs`; unreferenced/orphan objects are unreadable, and
listing object names is owner/Admin only (NGOs never list).

### Claims model (DEC-10) and the production 2-document limit

`users/{uid}.role` is the source of truth; trusted Cloud Functions
mirror the **full** claims object `{role, accountStatus,
verificationStatus}` into the ID token on every trusted write
(`role` `"Donor"|"NGO"|"Admin"`, `accountStatus`
`"active"|"suspended"`, `verificationStatus` for NGOs
`"notSubmitted"|"pending"|"verified"|"rejected"|"suspended"`,
`null` for Donor/Admin — see `functions/README.md`). All trusted
writers maintain the full merged object; no partial write exists.

Production Storage rules may read at most **2 unique Firestore
documents per evaluation** via cross-service `firestore.get()`;
the emulator does not enforce this. The pre-fix verified-NGO read
read `users` + `ngoProfiles` + `donations` (3), plus
`activePickupRequests` on the closed-listing lock path (4), so it
was expected to deny in production despite emulator passes. The
NGO read now authorises from claims alone
(`role == "NGO" && accountStatus == "active" &&
verificationStatus == "verified"` on `request.auth.token`) and
keeps only the donation read (plus the lock read when closed).
The admin path keeps its trusted-document check as stale-claim
defence (it already fits); owner paths are unchanged. Unique
documents read per success path (`exists()` + `get()` of one
document count once; claim checks read none; `get` branches are
ordered claim-only-NGO → admin → owner so a preceding failed
branch adds no document beyond the succeeding branch's set):

| Success path | Unique Firestore docs | Count |
|---|---|---|
| Owner get / list | `users/{uid}` | 1 |
| Owner create/update (upload) | `users/{uid}`, `donations/{id}` | 2 |
| Owner delete | `users/{uid}`, `donations/{id}` | 2 |
| Admin get | `users/{uid}`, `donations/{id}` | 2 |
| Admin list | `users/{uid}` | 1 |
| Verified-NGO get, open listing | `donations/{id}` | 1 |
| Verified-NGO get, closed + active lock | `donations/{id}`, `activePickupRequests/{id}_{uid}` | 2 |

**Revocation lag (accepted residual):** claims refresh on
sign-in, roughly hourly, or on a forced client token refresh, so
a just-suspended or just-unverified NGO may keep reading donation
photos for up to ~1 hour after the document change. The lag is
bounded to photo reads — Firestore rules and Functions read the
trusted documents, so requests, approvals, private
address/contact and every write stop immediately. The admin path
has no lag (document check kept). This behaviour is pinned by an
emulator test (`tests/rules/storage.test.js`, stale-claim case).

**Backfill before deploy:** accounts created before claims
mirroring may carry role-only claims or none; the NGO photo read
denies on missing/partial claims (fail closed). Run the owner
backfill in `functions/README.md` ("Backfill existing accounts'
claims") in each project before deploying these rules there.

Interim boundary: any future read branch added to `firestore.rules`
must be mirrored in `storage.rules` by hand. NGO verification
documents have no Storage path yet — their upload phase has not
landed, and the catch-all denies them.

### Production verification still required (in dev)

Two emulator divergences mean emulator passes do **not** prove
these production behaviours; both must be verified against the
dev project before production deploy:

1. **Null fields:** the Storage emulator's cross-service
   `firestore.get()` throws when the target document contains a
   null field (firebase-tools #5251), so the emulator suite seeds
   donations without null-valued keys. Production donation
   documents do contain nulls (`preparedOrPackedAt`, `expiredAt`,
   `moderationReason`, `statusBeforeReview`,
   `lastWorkflowRequestId`). Verify in dev that a real donation
   document with those nulls still authorises owner/admin/NGO
   photo reads.
2. **Download tokens:** the emulator strips/consumes
   `firebaseStorageDownloadTokens` before rules evaluation, so a
   token-only upload succeeds there; the rules deny it twice over
   (explicit key + empty metadata) and production stores the token
   as object custom metadata visible to rules. Verify in dev that
   a client-set download token is denied.

## Orphan cleanup

- Replace: upload the new object first, then delete the old — a
  failed upload leaves the existing photo and reference untouched.
- Remove in the edit form: the object is deleted on save, in the
  same queued chain that persists the kept references.
- Cancel: references are cleared in the cancel write (owner content
  write, or the pickup batch's workflow write — rules allow a
  workflow write to only clear `imageRefs`, owner only), then the
  objects are deleted on the persistence chain.
- Failed upload: no reference is stored; the donation keeps its
  previous references and the failure surfaces in
  `donationSyncError`.
- Admin hide/remove: photos are retained (moderation may restore
  the listing; an admin cannot delete another user's objects under
  these rules). Permanent-removal cleanup is deferred to trusted
  logic after Functions deploy — recorded, not silent.

## Owner actions still required

1. Run the emulator rules suite on Windows
   (`tests/rules/README.md`) — it cannot run in the build VM.
2. Backfill existing accounts' claims in dev, then prod
   (`functions/README.md`), before deploying these rules to
   either project.
3. Confirm the Storage bucket exists in each project in the
   Console (creating it is a Console action; if it needs Blaze,
   that is the DEC-05 decision), and confirm bucket/Firestore
   locations for the DEC-09 region check.
4. Deploy to dev first
   (`firebase deploy --only storage --project
   foodlink-donor-app-dev-2026`), run the null-field and
   download-token production verifications above plus the photo
   lifecycle checks there, then deploy to prod naming
   `foodlink-donor-app-2026` explicitly. Never deploy these rules
   as-is without the backfill + dev verification steps.
5. Windows verification: register/sign in as a donor, create a
   donation with photos, confirm upload progress, the objects under
   `donations/{uid}/{donationId}/images/`, display on donor + NGO
   details, replace/remove, cancel cleanup, a second donor being
   refused write access to the first donor's path, and a verified
   NGO (fresh claims) reading photos of an open listing and of a
   closed listing it holds an active lock on.
