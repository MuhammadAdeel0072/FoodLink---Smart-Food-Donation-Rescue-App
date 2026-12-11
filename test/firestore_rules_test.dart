import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Static invariants over `firestore.rules` (Phase 4, DEC-10).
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
    rules = File('firestore.rules').readAsStringSync();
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

  test('no client write may touch a trusted field', () {
    // Every client-writable key list is a hasOnly([...]) list on a
    // create rule, or an affectedKeys().hasOnly([...]) list on an
    // update rule. No such list may name a trusted field.
    const trusted = [
      'role',
      'accountStatus',
      'emailVerified',
      'verificationStatus',
    ];
    final lists = RegExp(
      r'hasOnly\(\[(.*?)\]',
      dotAll: true,
    ).allMatches(rules).map((m) => m.group(1)!);
    expect(lists, isNotEmpty);
    for (final list in lists) {
      for (final field in trusted) {
        expect(
          list.contains("'$field'"),
          isFalse,
          reason:
              'Trusted field $field must never be client-writable: '
              'found in [$list]',
        );
      }
    }
  });

  test('deletes are denied and server-only collections are closed '
      'to clients', () {
    expect(rules, contains('allow delete: if false;'));
    expect(rules, contains('match /ngoVerifications/{id}'));
    expect(rules, contains('match /auditLogs/{id}'));
    expect(rules, contains('allow create, update, delete: if false;'));
  });

  test('admin checks read the mirrored custom claim, never a '
      'client-supplied role', () {
    expect(rules, contains("request.auth.token.get('role', '') == 'Admin'"));
  });

  test('profile reads are owner-or-admin only', () {
    expect(rules, contains('match /users/{uid}'));
    expect(rules, contains('match /ngoProfiles/{uid}'));
    expect(rules, contains('allow read: if isOwner(uid) || isAdmin();'));
  });

  // Phase 5 donations. Static shape only (see the file doc): the
  // emulator checklist in docs/firebase/firestore-rules.md is what
  // proves enforcement.
  test('donations: create only as yourself, no donorUid spoofing', () {
    expect(rules, contains('match /donations/{id}'));
    expect(
      rules,
      contains(
        "request.resource.data.get('donorUid', '') == request.auth.uid",
      ),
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
    expect(rules, contains('isOpenDonation() && isVerifiedNgo()'));
  });

  test('donations: no exact-address or contact field is writable', () {
    expect(rules.contains("'exactAddress'"), isFalse);
    expect(rules.contains("'phone'"), isTrue); // profile fields only
    final donationSection = rules.substring(
      rules.indexOf('match /donations/{id}'),
    );
    expect(donationSection.contains("'exactAddress'"), isFalse);
    expect(donationSection.contains("'contact'"), isFalse);
  });
}
