import 'package:foodlink/models/user_model.dart';

/// Seeded sample user profiles — TEST CODE ONLY (Phase 5, DEC-18
/// Option A: demo accounts exist only in the Firebase Auth emulator
/// / test fakes, never in production code paths). The production
/// demo preview and one-tap sample sign-in were removed in Phase 5;
/// these fixtures seed the in-memory test fake so workflow tests can
/// drive each role. No password is stored here; test credentials
/// live in `test/support/test_auth.dart`.
///
/// Every sample account is marked `emailVerified: true` (Phase 3):
/// there is no real email behind a fictional account, so there is
/// nothing to verify. Registered accounts always start unverified.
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
