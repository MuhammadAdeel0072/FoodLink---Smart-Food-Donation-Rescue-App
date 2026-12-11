/// User-facing strings for registration, profile editing and the demo
/// preview (SRS FR-01, FR-02, FR-06, FR-09). Centralised so Urdu can be
/// added later (NFR-12).
class AccountStrings {
  AccountStrings._();

  // Profile editing (FR-06)
  static const String discardTitle = 'Discard changes?';
  static const String discardMessage =
      'Your changes to this profile have not been saved.';
  static const String discard = 'Discard';
  static const String keepEditing = 'Keep editing';
  static const String emailLocked =
      'Your sign-in email cannot be changed in this prototype.';
  static const String roleLocked =
      'The account type is set when the account is created and cannot be '
      'changed here.';
  static const String notSignedInTitle = 'Profile not available';
  static const String donorOnlyMessage =
      'Sign in with a donor account to edit a donor profile.';
  static const String ngoVerificationKept =
      'Saving your profile does not change your verification status. Only '
      'an administrator can verify an organisation.';
  static const String ngoIdentityChangeNote =
      'Changing the organisation name, official email or address notifies '
      'administrators so they can re-check your verification.';

  // Registration (FR-01, FR-09)
  static const String registrationFailed =
      'Your account could not be created. Your details are kept; please '
      'try again.';
  static const String loginFailed =
      'You could not be signed in. Please try again.';
  static const String prototypeAuthNote =
      'Accounts are secured with Firebase Authentication.';

  // Email verification and password reset (FR-03, Phase 3)
  static const String verifyEmailTitle = 'Verify your email address';
  static const String verifyEmailBody =
      'We sent a verification email when your account was created. '
      'Verify your email to request donations as an NGO — your NGO '
      'verification status is separate and is not affected.';
  static const String resendVerification = 'Resend verification email';
  static const String verificationEmailSent =
      'Verification email sent. Please check your inbox (and spam folder).';
  static const String verificationCheckAgain =
      "I've verified — check again";
  static const String verificationStillPending =
      'Your email is not verified yet. Check your inbox, or resend the '
      'verification email.';
  static const String emailVerifiedMessage = 'Your email is verified.';
  static const String forgotPassword = 'Forgot password?';
  static const String resetPasswordTitle = 'Reset your password';
  static const String resetPasswordBody =
      'Enter the email you registered with. If an account exists for '
      'this email, a password-reset link will be sent to it.';
  static const String sendResetEmail = 'Send reset email';
  static const String resetEmailSent =
      'If an account exists for this email, a password-reset link has '
      'been sent. Please check your inbox (and spam folder).';

  // Demo preview (DEC-18 interim)
  static const String demoPreview = 'Demo preview';
  static const String demoPreviewButton = 'Demo preview (sample data)';
  static const String demoPreviewTitle = 'Explore with sample data';
  static const String demoPreviewIntro =
      'The demo preview opens FoodLink as one of the built-in sample '
      'accounts so you can see how each role works. It is not a real '
      'account and it is not a way to sign in.';
  static const List<String> demoPreviewFacts = [
    'All people, organisations and donations in the preview are fictional '
        'sample data.',
    'Sample NGOs are marked "Verified (demo)". No administrator has '
        'reviewed them and they are not real organisations.',
    'The same rules apply as for any account: roles, suspension and NGO '
        'verification are still checked.',
    'Nothing is saved: the app keeps data only until it is closed.',
  ];
  static const String demoAsDonor = 'Preview as the sample donor';
  static const String demoAsNgo = 'Preview as the sample NGO';
  static const String demoAsAdmin = 'Preview as the sample administrator';
  static const String demoDonorSubtitle =
      'Adeel Khan (sample): list food and review NGO requests.';
  static const String demoNgoSubtitle =
      'Iqtedar NGO (sample, verified for the demo only): browse and '
      'request donations.';
  static const String demoAdminSubtitle =
      'FoodLink Administrator (sample): verification, moderation and '
      'reports.';
  static const String demoBanner =
      'Demo preview · sample data, not a real account';
  static const String sampleAccountLabel = 'Sample account (demo)';
}
