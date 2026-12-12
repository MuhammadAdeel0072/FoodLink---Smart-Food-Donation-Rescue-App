# FoodLink — Push Notifications (Phase 9, FR-56)

> **Superseded in part (2026-12-12 Spark scope decision).**
> FoodLink is a university semester project / academic demo on the
> free Spark plan: no Blaze, no Cloud Functions deployment, no
> Storage bucket, no custom claims. Where this document describes
> Blaze/Functions/claims/Storage as required or pending deployment,
> it is historical. Current design and status:
> `final-report.md` (READY FOR ACADEMIC DEMO SETUP).


**Current status (Spark demo): in-app realtime notifications are
the notification system and work on the free plan. FCM push
*sending* is Blaze/Functions-gated, optional, and not deployed** —
a closed app receives nothing until reopened. The push design
below is the optional future path.

**Historical status: code, rules, Functions source and tests only. Push is NOT
operational.** Nothing is deployed: delivery needs the Cloud
Functions deployment (Blaze billing, DEC-05 + DEC-09), the rules
deployment, and the Console/platform configuration listed at the
end of this document. Until then no push arrives on any device;
the in-app `notifications/{id}` record remains the durable history
(FR-58) and the app works fully without push permission.

## Architecture — one event source

The workflow already writes an in-app notification document for
every meaningful event (Phase 6). Push adds no second event path:

```
workflow action
  └─ notifications/{id}            (in-app record, durable)
       └─ sendPushForNotification  (trusted trigger, Admin SDK)
            ├─ pushDeliveries/{id} claim   (idempotency)
            ├─ resolve recipients from trusted users docs
            ├─ deviceTokens where uid == recipient
            └─ FCM sendEachForMulticast → prune invalid tokens
```

- The client **never sends** a push and never names a recipient.
  It only registers its own device token, displays foreground
  messages in-app, and routes taps.
- Payloads carry the in-app record's generic title/body plus
  routing data only (`type`, `relatedDonationId`,
  `relatedRequestId`, `notificationId`) — never an exact address,
  phone number or pickup code (FR-59).
- Duplicate prevention is layered: the `pushDeliveries` claim
  makes delivery idempotent per notification document
  (at-most-once; a crash after the claim loses the push, never
  duplicates it), the Android tag / APNs collapse ID
  (`type:entity`) replaces a repeat on-device, and the client
  suppresses a message it has already handled.

## Event catalogue

Every type the workflow writes is push-worthy; an unknown type is
never pushed. The catalogue is mirrored in Dart
(`pushNotificationTypes`, `lib/repositories/push_notification_service.dart`)
and Functions (`pushNotificationTypes`, `functions/src/validation.ts`)
— keep the two in step.

| Group | Types | Recipient |
|---|---|---|
| Pickup requests | `requestReceived` | donor |
| | `requestApproved`, `requestRejected`, `handoverConfirmed` | NGO |
| | `requestCancelled`, `rescheduleProposed`, `pickupCancelled`, `pickupExpired`, `collectionRefused`, `noShowReported` | the other participant (Admin copy where the workflow writes one) |
| Donation status | `donationUpdated`, `donationCancelled`, `donationCollected`, `donationDelivered`, `donationExpired`, `donationHidden`, `donationRemoved`, `donationRestored` | participant(s) per workflow |
| Account / verification | `verificationSubmitted` | Admins |
| | `verificationDecision` | the NGO (even if suspended) |
| | `accountStatusChanged` | the account holder (even if suspended) |
| Disputes / issues | `disputeOpened`, `disputeResolved`, `issueReported`, `issueUpdated` | Admins / participants per workflow |

Recipient resolution (trusted, `planPushDelivery`): direct
recipient only while their trusted account is active — except
`accountStatusChanged`/`verificationDecision`, which must reach a
suspended account; Admin-role notifications go to every active
Admin; the actor is never notified about their own action.

## Device tokens

`deviceTokens/{id}` — `uid`, `token`, `platform`, `createdAt`,
`updatedAt` (implementation plan §3/§6).

- **Registration:** on sign-in the app requests permission; if
  granted (or iOS provisional) it stores the FCM token.
  Re-registering the same device refreshes `updatedAt` in place.
- **Permission denied:** nothing is stored, nothing breaks.
  In-app notifications are unaffected. The app does not nag.
- **Refresh:** a rotated token replaces the stored one; the
  superseded document is removed.
- **Logout:** the token document is deleted before the Auth
  session ends (`DonorState.signOut`), while the owner's rules
  still allow it. Best-effort — a failure never blocks logout.
- **Same device, different user:** trusted logic
  (`cleanupDeviceToken` trigger) deletes every other document
  holding that token, so a device only receives the current
  user's pushes.
- **Pruning:** tokens FCM reports as unregistered/invalid are
  deleted at send time; `pruneDeviceTokens` (weekly) deletes
  tokens untouched for 270 days.
- **Rules:** own-token read/create/update/delete only, closed
  field list, `uid` immutable, platform enum, token length cap.
  No Admin read of other users' tokens. `pushDeliveries` is
  server-only (no client read or write).

## Client behaviour

- Foreground: system banner suppressed; the app shows an in-app
  SnackBar with a View action.
- Background/terminated tap: routes to the signed-in role's
  notification surface (Donor/NGO notifications, Admin
  dashboard), where the existing per-item targets open the
  donation/request/account screen. Signed-out or unknown-type
  payloads route nowhere.
- Android: `POST_NOTIFICATIONS` permission, default channel
  `foodlink_default` ("FoodLink updates", created in
  `MainActivity`, named in the manifest meta-data and the payload).

## Outstanding configuration (owner steps, in order)

1. **Rules deploy** (after the emulator checklist in
   `firestore-rules.md`): `firebase deploy --only firestore:rules`
   — includes `deviceTokens` + `pushDeliveries`.
2. **DEC-09 + Blaze approval**, then
   `firebase deploy --only functions` — delivers
   `sendPushForNotification`, `cleanupDeviceToken`,
   `pruneDeviceTokens` with the rest. Confirm the Cloud Scheduler
   jobs exist after deploy.
3. **Android:** `google-services.json` is already committed
   (DEC-13). Verify on a real Android 13+ device: permission
   prompt after sign-in, channel present in system settings,
   background/terminated tap routing. No Console change is needed
   for FCM on Android beyond the existing app registration.
4. **iOS / APNs (not done, needs a Mac + Apple Developer
   account):**
   - Create an APNs Auth Key (`.p8`) in the Apple Developer
     portal and upload it in Firebase Console → Project settings
     → Cloud Messaging → Apple app configuration (key ID + team
     ID). Never commit the `.p8`.
   - In Xcode: add the **Push Notifications** capability and
     **Background Modes → Remote notifications** (the
     `UIBackgroundModes` entry is already in `Info.plist`); this
     creates the `aps-environment` entitlement — set it to
     `production` for release builds.
   - Verify on a physical iPhone (simulators do not receive
     APNs pushes): permission prompt, token stored, foreground,
     background and terminated delivery + tap routing.
5. **Windows/device verification:** `flutter pub get`,
   `flutter analyze`, `flutter test`; `npm test` in `functions/`;
   emulator rules tests (`tests/rules/`); then end-to-end with
   real Donor/NGO/Admin accounts: request → donor push,
   approve/reject → NGO push, verification decision → NGO push,
   suspension → account push, duplicate trigger sends once,
   logout stops delivery to that device, second user on the same
   device receives only their own pushes.

## Deliberate limits

- At-most-once delivery (claim before send): a lost push is
  acceptable, a duplicate is not; the in-app record is durable.
- No notification preferences/quiet hours, no rich media, no
  topic broadcasts — out of scope for Phase 9.
- App Check remains plan-only (implementation plan §6).
