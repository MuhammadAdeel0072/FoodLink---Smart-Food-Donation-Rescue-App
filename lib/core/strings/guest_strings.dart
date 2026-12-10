/// User-facing Guest strings, kept in one place so Urdu can be added
/// later (SRS NFR-12).
class GuestStrings {
  GuestStrings._();

  static const String exploreAsGuest = 'Explore as guest';
  static const String guestBadge = 'Browsing as guest';

  // Navigation
  static const String navHome = 'Home';
  static const String navHowItWorks = 'How it works';
  static const String navSafety = 'Food safety';
  static const String navJoin = 'Join';

  // Home
  static const String homeTitle = 'Welcome to FoodLink';
  static const String purpose =
      'FoodLink connects people and businesses with surplus food to '
      'verified NGOs, so edible food reaches people before its safe-use '
      'deadline instead of going to waste.';
  static const String lockedTitle = 'Donations near you';
  static const String lockedBody =
      'Live donation listings, pickup areas and contact details are only '
      'shown to signed-in, verified NGOs. Sign in or create an account to '
      'continue.';
  static const String signInRequiredTitle = 'Sign in to continue';
  static String signInRequiredBody(String feature) =>
      '$feature is available to signed-in accounts only. Guests can read '
      'about FoodLink and its food-safety guidance, but cannot see donation '
      'details, addresses or contacts, or take actions.';

  // How it works (SRS §6.1)
  static const List<(String, String)> donorSteps = [
    ('Create an account', 'Register as a donor and complete your profile.'),
    (
      'List surplus food',
      'Add what it is, how much, its safe-use deadline, when it can be '
          'collected and the general area. Exact address stays private.',
    ),
    (
      'Review NGO requests',
      'Verified NGOs request a quantity and propose a pickup time. You '
          'approve or decline each request.',
    ),
    (
      'Confirm the pickup',
      'After approval you share pickup instructions with that NGO only.',
    ),
    (
      'See the outcome',
      'The NGO records collection and distribution, and you see the '
          'impact in your history.',
    ),
  ];
  static const List<(String, String)> ngoSteps = [
    ('Register your organisation', 'Create an NGO account and profile.'),
    (
      'Get verified',
      'Submit registration details. An administrator reviews them before '
          'you can request food.',
    ),
    (
      'Find food',
      'Browse listings sorted by the earliest safe-use deadline, filtered '
          'by category, area, quantity and pickup time.',
    ),
    (
      'Request and collect',
      'Request a quantity, agree the pickup with the donor and record what '
          'you collected.',
    ),
    (
      'Record distribution',
      'Record how much was distributed and roughly how many people were '
          'served. No personal details of recipients are stored.',
    ),
  ];

  // Safety (SRS FR-71, BR-03)
  static const String safetyTitle = 'General food-safety guidance';
  static const String disclaimerTitle = 'FoodLink does not certify food';
  static const String disclaimer =
      'FoodLink does not inspect or certify food as safe. Donors are '
      'responsible for sharing only food they believe is safe, and NGOs '
      'check food at collection. A listing being shown first because of its '
      'deadline is not a safety rating.';
  static const String interimGuidanceNote =
      'General guidance only. Local food-handling rules for the pilot area '
      'are still to be confirmed (DEC-07).';
  static const List<String> donorSafety = [
    'Only share food you would be comfortable eating yourself.',
    'Give an honest safe-use deadline and storage method.',
    'List known ingredients and allergens.',
    'Use clean, closed packaging, and keep hot or chilled food at the right '
        'temperature until pickup.',
  ];

  // Join
  static const String joinTitle = 'Join FoodLink';
  static const String joinDonor = 'Register as a donor';
  static const String joinDonorSub = 'Share surplus food';
  static const String joinNgo = 'Register as an NGO';
  static const String joinNgoSub = 'Request food for your community';
  static const String signIn = 'Sign in';
  static const String signInSub = 'Already have an account';
  static const String adminNote =
      'Administrator accounts cannot be created by registration. They are '
      'provisioned by FoodLink.';
}
