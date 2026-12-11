# FoodLink — Firebase Storage: donation photos (Phase 7)

Status: **implemented in code, not deployed.** `storage.rules` is in
the repo and wired in `firebase.json`; deploying it is owner-only
(`firebase deploy --only storage`) and has not been done. No Blaze
billing, no Console changes.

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
a token that bypasses Storage rules for anyone holding it, while a
path is resolved through the image store under the viewer's own
auth, so the rules read model still applies at display time.

## Limits (DEC-19)

JPEG or PNG only, at most 5 MB each, at most 5 photos per donation.

Enforced in three places:

1. Picking (`validateAttachment`): content type sniffed from the
   file's first bytes, size, extension agreement, count.
2. The image store (`validateDonationImageUpload`): ownership
   (`actorUid == donorUid`), type, size, sniffed-type match, count —
   all before any bytes move.
3. `storage.rules`: owner-only write under the owner's UID path,
   `image/jpeg|png`, ≤5 MB. The count limit cannot be expressed in
   Storage rules; it is enforced by (1) and (2), and by trusted
   logic after Functions deploy.

## Read model

Mirrors the Firestore donation read model: the owner, an admin
(mirrored custom claim, DEC-10 — closed until Functions mirror it),
or a verified active NGO while the listing is open or while it holds
the pickup lock. The NGO/donation checks read the trusted Firestore
documents via the cross-service `firestore.get()`.

Interim boundary: any future read branch added to `firestore.rules`
must be mirrored in `storage.rules` by hand (Phase 8 audit checks
the pair). NGO verification documents have no Storage path yet —
their upload phase has not landed, and the catch-all denies them.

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

1. Review and deploy `storage.rules`
   (`firebase deploy --only storage`).
2. Confirm the Storage bucket exists for
   `foodlink-donor-app-2026` in the Console (creating it is a
   Console action; if it needs Blaze, that is the DEC-05 decision).
3. Windows verification: register/sign in as a donor, create a
   donation with photos, confirm upload progress, the objects under
   `donations/{uid}/{donationId}/images/`, display on donor + NGO
   details, replace/remove, cancel cleanup, and a second donor
   being refused write access to the first donor's path.
