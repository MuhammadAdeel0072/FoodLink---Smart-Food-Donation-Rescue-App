import '../models/user_model.dart';

/// Seeded sample (demo) user profiles.
///
/// These are the fictional demo accounts the app ships with for the
/// labelled "Demo preview" (DEC-18 interim) and for the seeded sample
/// data (donations, requests, notifications). They are **profiles
/// only**: no password is stored here or anywhere else. Demo sign-in
/// performs no credential check by design — the preview is a labelled
/// demo entry, not a login — and its removal (with the sample accounts)
/// belongs to Phase 5 (DEC-18 Option A: demo accounts exist only in the
/// Auth emulator).
///
/// Both authentication implementations share this list so the sample
/// data is identical whichever repository is in use: the test fake uses
/// it as its seed, and [FirebaseAuthRepository] uses it for the demo
/// preview and the admin user lists. Test credentials for these
/// accounts live only in test code (see `test/support/test_auth.dart`);
/// production code never holds them.
///
/// Every sample account is marked `emailVerified: true` (Phase 3):
/// there is no real email behind a fictional demo account, so there
/// is nothing to verify — and the demo preview must keep working
/// (including a sample NGO requesting donations) without a verification
/// inbox that does not exist. Registered accounts always start
/// unverified; only these fixtures are exempt.
const List<UserModel> sampleUsers = <UserModel>[
  UserModel(
    id: 'donor-1',
    name: 'Adeel Khan',
    email: 'adeel@foodlink.demo',
    phone: '0300-1234567',
    role: 'Donor',
    isSampleAccount: true,
    emailVerified: true,
  ),
  UserModel(
    id: 'ngo-1',
    name: 'Community Kitchen',
    email: 'community@foodlink.demo',
    officialEmail: 'community@foodlink.demo',
    phone: '0301-1111111',
    role: 'NGO',
    isSampleAccount: true,
    emailVerified: true,
    // Demo only (DEC-18): "verified" is sample data, not a real
    // administrator review, and is labelled "(demo)" in the app.
    verificationStatus: NgoVerificationStatus.verified,
    verificationIsDemo: true,
    contactPerson: 'Sana Iqbal',
    workingArea: 'G-9, Islamabad',
    organizationAddress: 'Demo address, G-9 Markaz, Islamabad',
    serviceArea: 'Families in G-9 and G-10',
  ),
  UserModel(
    id: 'ngo-2',
    name: 'Hope Foundation',
    email: 'hope@foodlink.demo',
    officialEmail: 'hope@foodlink.demo',
    phone: '0302-2222222',
    role: 'NGO',
    isSampleAccount: true,
    emailVerified: true,
    // Demo only (DEC-18): "verified" is sample data, not a real
    // administrator review, and is labelled "(demo)" in the app.
    verificationStatus: NgoVerificationStatus.verified,
    verificationIsDemo: true,
    contactPerson: 'Bilal Ahmed',
    workingArea: 'F-7, Islamabad',
    organizationAddress: 'Demo address, F-7 Markaz, Islamabad',
    serviceArea: 'Shelters in F-6 and F-7',
  ),
  UserModel(
    id: 'ngo-3',
    name: 'City Food Bank',
    email: 'cityfood@foodlink.demo',
    officialEmail: 'cityfood@foodlink.demo',
    phone: '0303-3333333',
    role: 'NGO',
    isSampleAccount: true,
    emailVerified: true,
    // Demo only (DEC-18): "verified" is sample data, not a real
    // administrator review, and is labelled "(demo)" in the app.
    verificationStatus: NgoVerificationStatus.verified,
    verificationIsDemo: true,
    contactPerson: 'Ayesha Malik',
    workingArea: 'I-8, Islamabad',
    organizationAddress: 'Demo address, I-8 Markaz, Islamabad',
    serviceArea: 'Community pantries across Islamabad',
  ),
  // Restored original NGO demo account (from the pre-simplification
  // code): profile data copied verbatim from the original seed.
  UserModel(
    id: 'ngo-iqtedar',
    name: 'Iqtedar NGO',
    email: 'iqtedarNGO@gmail.com',
    officialEmail: 'iqtedarNGO@gmail.com',
    phone: '+923001112223',
    role: 'NGO',
    isSampleAccount: true,
    emailVerified: true,
    ngoDescription: 'Supporting local communities through food rescue.',
    workingArea: 'Islamabad',
    communitiesServed: 'Families in need',
    contactPerson: 'Iqtedar Ahmed',
    organizationAddress: 'Demo address, Blue Area, Islamabad',
    serviceArea: 'Islamabad and Rawalpindi',
    // Demo only (DEC-18): "verified" is sample data, not a real
    // administrator review, and is labelled "(demo)" in the app.
    verificationStatus: NgoVerificationStatus.verified,
    verificationIsDemo: true,
  ),
  // Restored original Admin demo account (from the
  // pre-simplification code).
  UserModel(
    id: 'admin-1',
    name: 'FoodLink Administrator',
    email: 'admin@gmail.com',
    phone: '',
    role: 'Admin',
    isSampleAccount: true,
    emailVerified: true,
  ),
];
