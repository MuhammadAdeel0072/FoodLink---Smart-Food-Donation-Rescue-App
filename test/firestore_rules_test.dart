import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Static invariants over `firestore.rules` (Spark free-plan
/// redesign: document-based authorisation, no claims/Functions).
///
/// These do NOT prove the rules engine enforces anything — that
/// needs the Firebase Emulator Suite with
/// `@firebase/rules-unit-testing`, which cannot run in this VM (no
/// Firebase CLI, no Java; see `docs/firebase/firestore-rules.md`
/// for the emulator checklist). What they do prove is that the
/// file in the repo keeps its intended shape: deny by default, no
/// permissive grant, and no rule that lets a client write a trusted
/// field. A future edit that accidentally opens a hole fails here
/// first.
void main() {
  late String rules;

  setUpAll(() {
    // Normalize CRLF (Windows checkout) so multi-line literals match.
    rules = File('firestore.rules').readAsStringSync().replaceAll('\r\n', '\n');
  });

  test('the rules file exists and targets Firestore', () {
    expect(rules, contains("rules_version = '2';"));
    expect(rules, contains('service cloud.firestore'));
  });

  test('deny by default: the catch-all denies every unlisted '
      'collection', () {
    expect(rules, contains('match /{document=**}'));
    expect(rules, contains('allow read, write: if false;'));
  });

  test('no permissive grant anywhere', () {
    expect(rules.contains('allow read, write: if true'), isFalse);
    expect(rules.contains('allow write: if true'), isFalse);
    expect(rules.contains('allow read: if true'), isFalse);
  });

  test('trusted fields are writable only in their guarded branches', () {
    // Spark model: role/accountStatus/verificationStatus appear in
    // allowlists, but only inside value-guarded branches (owner
    // Donor/NGO registration or one-time shell completion, admin
    // suspend, owner submit-to-pending, admin verification). The
    // emulator suite proves enforcement; here we pin the guards.
    expect(rules.contains('hasAdminClaim'), isFalse);
    expect(rules.contains("request.auth.token.get('role'"), isFalse);
    // No emailVerified mirror key is ever writable.
    final lists = RegExp(
      r'hasOnly\(\[(.*?)\]',
      dotAll: true,
    ).allMatches(rules).map((m) => m.group(1)!);
    expect(lists, isNotEmpty);
    for (final list in lists) {
      expect(list.contains("'emailVerified'"), isFalse);
    }
    // Role creation/completion is Donor/NGO only, never Admin.
    expect(rules, contains('function validRoleDonorType()'));
    expect(rules, contains("request.resource.data.get('role', '') == 'Donor'"));
    expect(rules, contains("request.resource.data.get('role', '') == 'NGO'"));
    // 'Admin' as a written role value never appears in a branch.
    expect(rules.contains("get('role', '') == 'Admin'"), isFalse);
    // Shell completion only while both keys are absent.
    expect(rules, contains("!('role' in resource.data)"));
    expect(rules, contains("!('accountStatus' in resource.data)"));
    // Admin cannot suspend self; verification submit is pending-only.
    expect(rules, contains('request.auth.uid != uid'));
    expect(
      rules,
      contains("oldVerificationStatus() in ['notSubmitted', 'rejected']"),
    );
  });

  test('deletes are denied; auditLogs is admin append-only and '
      'ngoVerifications stays server-only', () {
    expect(rules, contains('allow delete: if false;'));
    expect(rules, contains('match /ngoVerifications/{id}'));
    expect(rules, contains('match /auditLogs/{id}'));
    expect(rules, contains('allow create, update, delete: if false;'));
    final audit = rules.substring(
      rules.indexOf('match /auditLogs/{id}'),
      rules.indexOf('// ---- Phase 5/6 shared helpers'),
    );
    expect(audit, contains('allow create: if isAdmin()'));
    expect(audit, contains('allow update, delete: if false;'));
    expect(
      audit,
      contains(
        "request.resource.data.get('actorUid', '')\n"
        '             == request.auth.uid',
      ),
    );
  });

  test('admin is document-based only, never a custom claim', () {
    expect(
      rules,
      contains("function isAdmin() { return hasActiveRole('Admin'); }"),
    );
    expect(rules.contains('hasAdminClaim'), isFalse);
    expect(rules.contains("token.get('role'"), isFalse);
  });

  test('donationImages fixed-slot base64 shape is pinned', () {
    expect(rules, contains('match /donationImages/{donationId}'));
    expect(rules, contains('boundedString(data, 0, 240000)'));
    expect(rules, contains("'data1', 'data2', 'data3', 'data4',"));
    expect(rules, contains("'type1', 'type2', 'type3', 'type4', 'type5',"));
    // Slot refs on donations: donationImages/{id}/imageN.
    expect(rules, contains("'^donationImages/' + donationId"));
    expect(rules, contains(r"'/image[1-5]$'"));
    expect(rules.contains('/images/'), isFalse);
  });

  test('profile reads are owner-or-admin only', () {
    expect(rules, contains('match /users/{uid}'));
    expect(rules, contains('match /ngoProfiles/{uid}'));
    expect(
      rules,
      contains('allow read: if (resource == null && isSignedIn())'),
    );
  });

  // Phase 5 donations. Static shape only (see the file doc): the
  // emulator checklist in docs/firebase/firestore-rules.md is what
  // proves enforcement.
  test('donations: create only as yourself, no donorUid spoofing', () {
    expect(rules, contains('match /donations/{id}'));
    expect(
      rules,
      contains("request.resource.data.get('donorUid', '') == request.auth.uid"),
    );
    expect(rules, contains("'draft', 'available'"));
  });

  test('donations: owner update cannot change donorUid or createdAt', () {
    expect(rules, contains('isDonationOwner()'));
    expect(
      rules,
      contains(
        "request.resource.data.get('donorUid', '') == "
        "resource.data.get('donorUid', '')",
      ),
    );
  });

  test('donations: browse reads need a verified active NGO', () {
    expect(rules, contains('isVerifiedNgo()'));
    expect(rules, contains("== 'verified'"));
    // Browse read is factored (expression budget): the verified
    // check runs once and gates both open listings and lock
    // participants. Dropping either conjunct would open browse
    // reads to unverified NGOs or to closed listings.
    expect(
      rules,
      contains(
        '(isVerifiedNgo()\n'
        '            && (isOpenDonation() || hasDonationLock(id)))',
      ),
    );
    // isVerifiedNgo itself reads only trusted fields: NGO role,
    // active account, verified profile (missing docs fail closed).
    expect(rules, contains("u.get('role', '') == 'NGO'"));
    expect(rules, contains("u.get('accountStatus', '') == 'active'"));
    expect(rules, contains("p.get('verificationStatus', '') == 'verified'"));
  });

  test('donations: no exact-address or contact field is writable', () {
    expect(rules.contains("'phone'"), isTrue); // profile fields only
    // Phase 6: exactAddress exists, but only inside
    // donationPrivate — never in the donations match block.
    final start = rules.indexOf('match /donations/{id}');
    final end = rules.indexOf('match /pickupRequests/{id}');
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final donationSection = rules.substring(start, end);
    expect(donationSection.contains("'exactAddress'"), isFalse);
    expect(donationSection.contains("'pickupInstructions'"), isFalse);
    expect(donationSection.contains("'pickupCode'"), isFalse);
    expect(donationSection.contains("'contact'"), isFalse);
  });

  // Phase 6 pickup workflow. Static shape only (see the file doc).
  String section(String match, [String? nextMatch]) {
    final start = rules.indexOf(match);
    expect(start, greaterThanOrEqualTo(0), reason: 'missing $match');
    if (nextMatch == null) return rules.substring(start);
    final end = rules.indexOf(nextMatch, start);
    expect(end, greaterThan(start), reason: 'missing $nextMatch');
    return rules.substring(start, end);
  }

  test('phase 6: every workflow collection has explicit rules', () {
    for (final match in [
      'match /pickupRequests/{id}',
      'match /activePickupRequests/{lockId}',
      'match /allocations/{requestId}',
      'match /donationPrivate/{donationId}',
      'match /approvedNgos/{ngoUid}',
      'match /pickupRequestPrivate/{requestId}',
      'match /pickupCodeAttempts/{requestId}',
      'match /pickupEvents/{id}',
      'match /notifications/{id}',
      'match /distributionRecords/{requestId}',
    ]) {
      expect(rules, contains(match), reason: match);
    }
    // Deny-by-default catch-all still last.
    expect(
      rules.lastIndexOf('match /{document=**}'),
      greaterThan(rules.indexOf('match /distributionRecords/{requestId}')),
    );
  });

  test('phase 6: request creation requires an eligible NGO', () {
    expect(rules, contains('isEligibleNgoSelf()'));
    expect(
      rules,
      contains("request.auth.token.get('email_verified', false) == true"),
    );
    expect(rules, contains("== 'NGO'"));
    expect(rules, contains("== 'active'"));
    expect(rules, contains("== 'verified'"));
    final requests = section(
      'match /pickupRequests/{id}',
      'match /activePickupRequests/{lockId}',
    );
    // Quantity bounded by remaining, lock required in same batch.
    expect(requests, contains("'remainingQuantity'"));
    expect(requests, contains('lockAfterData('));
    expect(requests, contains("newStatus() == 'pending'"));
  });

  test('phase 6: donation counters initialise and stay consistent', () {
    expect(rules, contains('countersValid('));
    expect(
      rules,
      contains("request.resource.data.get('allocatedQuantity', -1) == 0"),
    );
    expect(
      rules,
      contains("request.resource.data.get('remainingQuantity', -1)"),
    );
    // Participant donation reads survive leaving the open states.
    expect(rules, contains('hasDonationLock(id)'));
  });

  test('phase 6: private address and code stay separated', () {
    final requests = section(
      'match /pickupRequests/{id}',
      'match /activePickupRequests/{lockId}',
    );
    // Participant-visible request keys exclude private fields.
    // Creation delegates to requestCreateOk; assert against its
    // actual keys().hasOnly([...]) allowlist (the branch function
    // definitions between allow create/update legitimately
    // reference 'pickupCode' for the collect comparison).
    expect(requests, contains('allow create: if requestCreateOk(id);'));
    final createFn = requests.substring(
      requests.indexOf('function requestCreateOk(id)'),
      requests.indexOf('allow create: if requestCreateOk(id);'),
    );
    final createKeys = RegExp(
      r'keys\(\)\.hasOnly\(\[(.*?)\]',
      dotAll: true,
    ).firstMatch(createFn)!.group(1)!;
    // Sanity: this is the request-create allowlist.
    expect(createKeys.contains("'donationId'"), isTrue);
    expect(createKeys.contains("'proposedPickupTime'"), isTrue);
    expect(createKeys.contains("'pickupInstructions'"), isFalse);
    expect(createKeys.contains("'pickupCode'"), isFalse);
    expect(createKeys.contains("'exactAddress'"), isFalse);

    final events = section(
      'match /pickupEvents/{id}',
      'match /notifications/{id}',
    );
    expect(events.contains("'pickupInstructions'"), isFalse);
    expect(events.contains("'pickupCode'"), isFalse);
    expect(events, contains('allow update, delete: if false;'));

    final notifications = section(
      'match /notifications/{id}',
      'match /distributionRecords/{requestId}',
    );
    expect(notifications.contains("'pickupInstructions'"), isFalse);
    expect(notifications.contains("'pickupCode'"), isFalse);
    expect(notifications.contains("'exactAddress'"), isFalse);

    // Code document: donor/admin read only, never the NGO.
    final code = section(
      'match /pickupRequestPrivate/{requestId}',
      'match /pickupCodeAttempts/{requestId}',
    );
    expect(rules, contains('never the NGO'));
    expect(code, contains(r".matches('^[0-9]{6}$')"));
    // Assert on the allow read statement itself (the create
    // wrapper function defined after it legitimately binds
    // ngoUid). Read grants: signed-in existence probe, Admin, or
    // the donor — never the NGO.
    final readStart = code.indexOf('allow read');
    final codeRead = code.substring(readStart, code.indexOf(';', readStart));
    expect(codeRead, contains('isAdmin()'));
    expect(
      codeRead,
      contains("resource.data.get('donorUid', '') == request.auth.uid"),
    );
    expect(codeRead.contains('ngoUid'), isFalse);

    // Private address gated on the active approvedNgos marker.
    final private = section(
      'match /donationPrivate/{donationId}',
      'match /pickupRequestPrivate/{requestId}',
    );
    expect(private, contains('approvedNgos'));
    expect(private, contains(".data.get('active', false) == true"));

    // Attempts capped and incremented by exactly one.
    final attempts = section(
      'match /pickupCodeAttempts/{requestId}',
      'match /pickupEvents/{id}',
    );
    expect(
      attempts,
      contains("request.resource.data.get('attemptCount', 0) == 1"),
    );
    expect(attempts, contains("+ 1"));
    expect(attempts, contains('<= 5'));
  });

  test('phase 6: admin is monitoring/moderation only', () {
    final requests = section(
      'match /pickupRequests/{id}',
      'match /activePickupRequests/{lockId}',
    );
    // Admin writes on a request are dispute close, closing
    // pending requests when removing the donation, and expiry —
    // never approve/reject/collect/deliver. Update dispatch is by
    // status transition into per-branch functions, so assert on
    // the branches themselves.
    String branchFn(String name) {
      final start = requests.indexOf('function $name(');
      expect(start, greaterThanOrEqualTo(0), reason: 'missing $name');
      final end = requests.indexOf('\n      function ', start + 10);
      return end < 0
          ? requests.substring(start)
          : requests.substring(start, end);
    }

    // Dispute close: admin-actor branch discriminator (actor is
    // document-based isAdmin() in the dispatcher), isAdmin()
    // recheck, disputed old status only.
    final disputeClose = branchFn('reqDisputeClose');
    expect(
      disputeClose,
      contains("let branch = oldStatus() == 'disputed' && actor == 'admin';"),
    );
    expect(disputeClose, contains('isAdmin()'));
    expect(disputeClose, contains("newStatus() == 'cancelled'"));
    // Dispatch reaches dispute close only from disputed.
    expect(
      requests,
      contains('reqDisputeClose(id, donorUid, ngoUid, donationId, actor, aff)'),
    );
    expect(requests, contains("oldStatus() == 'disputed'"));
    expect(requests, contains("oldStatus() == 'pending'"));
    expect('isAdmin()'.allMatches(requests).length, 6);
    // No admin approval/rejection/collection/delivery branch:
    // those branch functions never consult isAdmin at all.
    for (final name in [
      'reqApprove',
      'reqReject',
      'reqCollect',
      'reqDeliver',
    ]) {
      expect(
        branchFn(name).contains('isAdmin()'),
        isFalse,
        reason: '$name must not grant Admin a workflow transition',
      );
      expect(
        branchFn(name).contains("actor == 'admin'"),
        isFalse,
        reason: '$name must not grant Admin a workflow transition',
      );
    }
    expect(
      requests.contains("isAdmin()\n            && oldStatus() == 'pending'"),
      isFalse,
    );
  });

  test('phase 6: workflow deletes are denied', () {
    // One allow delete: if false per Phase 6 match block (plus the
    // Phase 4/5 ones); events deny update+delete together.
    expect(
      'allow delete: if false;'.allMatches(rules).length,
      greaterThanOrEqualTo(11),
    );
  });

  test('phase 6 reconciliation: client and rules shapes agree', () {
    // Null-or-zero request-create quantities (model null semantics).
    expect(rules, contains('nullOrZero('));
    // Counter arithmetic is validated by countersValid; the unused
    // nullOrNonNegNumber helper was removed because the production
    // rules compiler rejects too many database-scope functions
    // (emulator compiled it — production did not).
    expect(rules, contains('function countersValid(d)'));
    expect(rules.contains('nullOrNonNegNumber('), isFalse);
    // Client-recorded instants, server-stamped creation fields.
    expect(rules, contains('function clientTimestamp(v)'));
    expect(rules, contains("duration.value(5, 'm')"));
    expect(
      rules.contains(
        ".get('collectedAt', request.time)\n                 == request.time",
      ),
      isFalse,
    );
    // Collect: donorConfirmed map shape, quantity may be zero.
    expect(rules, contains("'donorConfirmed',"));
    expect(rules.contains('donorConfirmed\', false'), isFalse);
    // Approval: non-divisible full-lot delta.
    expect(rules, contains(".get('divisible', true) == false"));
    // Same-batch references use the after-state.
    final events = section(
      'match /pickupEvents/{id}',
      'match /notifications/{id}',
    );
    expect(events, contains('existsAfter('));
    expect(events, contains('requestAfterData('));
    expect(events, contains("'System'"));
    expect(events, contains("== 'FoodLink'"));
    final notifications = section(
      'match /notifications/{id}',
      'match /distributionRecords/{requestId}',
    );
    expect(notifications, contains('existsAfter('));
    expect(
      notifications,
      contains("request.resource.data.get('recipientRole', null) == null"),
    );
    expect(
      notifications,
      contains("request.resource.data.get('recipientRole', null) == 'Admin'"),
    );
    // Allocation statuses narrowed to the Dart values. Update
    // dispatch caches old/new status in lets (expression budget);
    // delivered is reachable only collected -> delivered, bound
    // to the request's after-state in the same batch.
    final allocations = section(
      'match /allocations/{requestId}',
      'match /donationPrivate/{donationId}',
    );
    expect(allocations, contains('let oldS = oldStatus();'));
    expect(allocations, contains('let newS = newStatus();'));
    expect(
      allocations,
      contains("(oldS == 'collected' && newS == 'delivered'"),
    );
    expect(allocations, contains("reqAfter.get('status', '') == 'delivered'"));
    expect(allocations.contains("'completed'"), isFalse);
    // Probing a not-yet-existing document inside a transaction
    // must not error-deny.
    expect(rules, contains('resource == null'));
    // Legacy donation counters may land in the creation batch:
    // the NGO workflow branch recognises the same-batch lock.
    expect(rules, contains('hasDonationLockAfter(id)'));
  });

  test('protected operations require a verified Auth email', () {
    // hasActiveRole (hence isAdmin/isActiveDonor/isActiveNgoRole)
    // and isVerifiedNgo both demand email_verified == true from
    // the caller's own token; a missing claim fails closed via
    // the false default. Setup branches (registration, NGO
    // profile create/submit, own-document reads) stay isOwner-only
    // and must NOT gain the check, or a new account could never
    // finish registering before verifying.
    final hasActiveRole = rules.substring(
      rules.indexOf('function hasActiveRole(role)'),
      rules.indexOf("function isAdmin()"),
    );
    expect(
      hasActiveRole,
      contains("request.auth.token.get('email_verified', false) == true"),
    );
    final isVerifiedNgo = rules.substring(
      rules.indexOf('function isVerifiedNgo()'),
      rules.indexOf('function isEligibleNgoUid(uid)'),
    );
    expect(
      isVerifiedNgo,
      contains("request.auth.token.get('email_verified', false) == true"),
    );
    // Exactly three token checks: hasActiveRole, isVerifiedNgo and
    // the pre-existing isEligibleNgoSelf. A fourth would mean a
    // setup branch was gated by accident (or a helper duplicated).
    expect(
      "request.auth.token.get('email_verified', false) == true"
          .allMatches(rules)
          .length,
      3,
    );
    // Registration create stays owner-only (no role helper, hence
    // no email gate): the create branch keys on isOwner(uid).
    final users = rules.substring(
      rules.indexOf('match /users/{uid}'),
      rules.indexOf('match /ngoProfiles/{uid}'),
    );
    expect(users, contains('allow create: if isOwner(uid)'));
    final ngoProfiles = rules.substring(
      rules.indexOf('match /ngoProfiles/{uid}'),
      rules.indexOf('match /ngoVerifications/{id}'),
    );
    expect(ngoProfiles, contains('allow create: if isOwner(uid)'));
  });

  test('Phase 3: appConfig/donorTypes public get, Admin-only write, '
      'bounded donorType string', () {
    // The category list is the only publicly readable document
    // (registration is pre-auth): get on the donorTypes docId only,
    // list denied, writes Admin-only with exact shape validation.
    final appConfig = rules.substring(
      rules.indexOf('match /appConfig/{docId}'),
      rules.indexOf('match /ngoProfiles/{uid}'),
    );
    expect(appConfig, contains("allow get: if docId == 'donorTypes';"));
    expect(appConfig, contains('allow list: if false;'));
    expect(
      appConfig,
      contains(
        "allow create, update: if docId == 'donorTypes'\n"
        '        && isAdmin() && validDonorTypesDoc();',
      ),
    );
    expect(
      appConfig,
      contains("allow delete: if docId == 'donorTypes' && isAdmin();"),
    );
    // Shape: exact keys, <=30 categories, each exactly
    // {name 1..50, active bool, sortOrder 0..1000}, server
    // updatedAt, updatedBy bound to the caller.
    expect(appConfig, contains("'categories', 'updatedAt', 'updatedBy'"));
    expect(appConfig, contains('let n = cats is list ? cats.size() : 31'));
    expect(
      appConfig,
      contains("c.keys().hasOnly(['name', 'active', 'sortOrder'])"),
    );
    expect(appConfig, contains("boundedString(c.get('name', null), 1, 50)"));
    expect(appConfig, contains("c.get('active', null) is bool"));
    expect(appConfig, contains("c.get('sortOrder', -1) >= 0"));
    expect(appConfig, contains('serverUpdatedAt()'));
    expect(
      appConfig,
      contains(
        "request.resource.data.get('updatedBy', '')\n"
        '               == request.auth.uid',
      ),
    );
    // Unrolled per-category checks cover every index 0..29.
    for (var i = 0; i < 30; i++) {
      expect(
        appConfig,
        contains('(n < ${i + 1} || validCategory(cats[$i]))'),
        reason: 'category index $i must be shape-checked',
      );
    }
    // donorType is a bounded string, not the old enum: Donor 1..50
    // (configured category or "Other" free text), NGO/Admin ''.
    expect(
      rules.contains("in ['Household', 'Restaurant', 'Bakery', 'Supermarket']"),
      isFalse,
    );
    final users = rules.substring(
      rules.indexOf('match /users/{uid}'),
      rules.indexOf('match /appConfig/{docId}'),
    );
    expect(users, contains('function validRoleDonorType()'));
    expect(
      users,
      contains("request.resource.data.get('donorType', null), 1, 50"),
    );
    expect(
      users,
      contains("resource.data.get('role', '') in ['NGO', 'Admin']"),
    );
  });

  test('production compiler: helpers live in their match blocks', () {
    // The production rules compiler rejects the ruleset when too
    // many functions are declared at database scope ("Ruleset is
    // too complex to compile"), even though the emulator accepts
    // it. Single-match helpers must stay inside their match block
    // (6-space indent); only shared helpers remain at database
    // scope (4-space indent), capped at the count production
    // accepted on the dev project (30).
    final databaseScope = RegExp(
      r'^    function \w+\(',
      multiLine: true,
    ).allMatches(rules).length;
    expect(databaseScope, lessThanOrEqualTo(30));
    for (final helper in [
      'validNgoProfileFields',
      'validCategory',
      'validCategories',
      'validDonorTypesDoc',
      'isDonationOwner',
      'isOpenDonation',
      'hasDonationLock',
      'donationTransitionLegal',
      'validImageRef',
      'validImageRefs',
      'validDonationContent',
      'donationStatusPlausible',
      'namedWorkflowDeltaMatches',
      'validProposal',
      'validNoShowReport',
      'validCollectionRejection',
      'validHandover',
      'lockReleasedAfter',
      'markerInactiveAfter',
      'markerActiveAfter',
      'allocationAfterStatus',
      'validPickupInstant',
    ]) {
      expect(
        rules,
        contains('\n      function $helper('),
        reason: '$helper must be declared inside its match block',
      );
      expect(
        rules.contains('\n    function $helper('),
        isFalse,
        reason: '$helper must not return to database scope',
      );
    }
  });
}
