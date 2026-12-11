import '../core/utils/validators.dart';
import '../models/user_model.dart';
import '../models/user_role.dart';

/// The registration or profile field an error belongs to, so a form can
/// show the message beside that field (SRS FR-09).
enum AccountField { name, email, phone, password }

/// A validation error for one account field. It is an [ArgumentError],
/// so callers that only catch [ArgumentError] keep working.
class AccountFieldError extends ArgumentError {
  AccountFieldError(this.field, String message) : super(message);

  final AccountField field;

  @override
  String get message => super.message as String;
}

/// Asynchronous authentication contract (Phase 1, DEC-08: keep the
/// [DonorState] singleton behind an async repository).
///
/// Two implementations exist:
///
/// * [FirebaseAuthRepository] — the production implementation, backed by
///   Firebase Authentication email/password. This is the default in the
///   app.
/// * [InMemoryLocalAuthRepository] — a test fake with the same contract
///   and no network. It is only ever constructed by tests; no production
///   code path reaches it.
///
/// Shape of the contract:
///
/// * [currentUser] and [users] are synchronous getters, mirroring
///   Firebase Auth itself (`FirebaseAuth.instance.currentUser` is
///   synchronous). They read the repository's cached session/profile
///   state, so the workflow layer — which is synchronous throughout —
///   does not change.
/// * Credential operations ([register], [login], [logout], [addUser])
///   are asynchronous: they talk to Firebase (or, in the fake, simulate
///   it). Callers must await them.
/// * Profile operations ([updateProfile], [updateUser], [getUserById],
///   [updateNgoProfile]) are synchronous: in Phase 1 the profile data
///   is the repository's in-memory record, and server-side profile
///   storage lands in Phase 4.
/// * [loginAsSampleDonor]/[loginAsSampleNgo]/[loginAsSampleAdmin] are
///   synchronous and local in both implementations: the demo preview
///   performs no credential check by design (DEC-18 interim; removal
///   belongs to Phase 5). They never touch Firebase.
///
/// Phase 3 adds email verification and password reset (FR-03):
/// [sendEmailVerification], [sendPasswordResetEmail] and
/// [refreshCurrentUser]. The verification flag lives on [UserModel]
/// ([UserModel.emailVerified], mirrored from the Firebase user) and is
/// refreshed with [refreshCurrentUser] — never set by client code
/// ([checkUpdateAllowed] refuses changes to it through [updateUser]).
/// Only NGO pickup requests are gated on it; it is separate from NGO
/// verification and never implies it.
///
/// Deliberately NOT in this phase (later phases own them):
///
/// * server-controlled roles, custom claims and Firestore user documents
///   (Phase 4) — [UserModel.role] is still a client-side string in
///   Phase 1, and the profile data held here is session-only: a restart
///   loses it, so a Firebase account whose profile was created in an
///   earlier session cannot be signed in to until Phase 4 persists
///   profiles (login fails closed with a clear message instead of
///   guessing a role).
///
/// Phase 4 (DEC-10) closes that gap: profiles persist in Firestore
/// ([ProfileRepository]) and `users/{uid}.role` is the role source of
/// truth. [FirebaseAuthRepository] resolves the profile from the
/// document on sign-in; a missing or malformed document fails closed
/// (sign out, no dashboard). Client-owned profile fields are written
/// through [ProfileRepository] only; role, account status, NGO
/// verification status and [UserModel.emailVerified] can never be
/// written by client code — [checkUpdateAllowed] refuses them through
/// [updateUser], and the only path that touches status/verification
/// is [updateTrustedFields], reserved for the guarded admin and
/// verification workflows ([DonorState.suspendUser] /
/// `activateUser`, `reviewNgoVerification`, `submitVerification`).
/// In the Firebase implementation that method updates the session
/// record only: the durable write belongs to the Cloud Functions
/// (`functions/`), which are not deployed until Blaze billing is
/// approved (DEC-05) — so an admin decision made in the app is
/// visible in this session and is re-read from the document at the
/// next sign-in. [firestore.rules] denies the same writes
/// server-side, so the repository guard is defence in depth, not
/// the enforcement.
abstract class AuthRepository {
  /// Shown when a registration email is already taken. It does not say
  /// whose account it is or anything about it (FR-09).
  static const String duplicateEmailMessage =
      'This email cannot be used for a new account. If you already have '
      'a FoodLink account, log in instead.';

  /// The signed-in user, or null when nobody is signed in.
  UserModel? get currentUser;

  /// All accounts known to this repository in this session (all roles).
  /// Needed for Admin counts and for looking up the NGO behind a pickup
  /// request. In Phase 1 this is the seeded sample accounts plus any
  /// accounts registered in this session.
  List<UserModel> get users;

  /// Emits the signed-in user whenever the session changes (sign-in,
  /// registration, sign-out, demo preview). The auth gate (Phase 2)
  /// listens to this. The stream emits the current session immediately
  /// on listen, then every change — matching Firebase Auth's own
  /// `authStateChanges` behaviour.
  Stream<UserModel?> get authStateChanges;

  /// Creates a Donor or NGO account and signs it in. Public registration
  /// cannot create an Admin ([UserRole.admin] is rejected).
  Future<UserModel> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    UserRole role = UserRole.donor,
    String? donorType,
  });

  /// Signs in with email and password. A wrong password and an unknown
  /// email fail with the same generic message (FR-09: no existence leak).
  Future<UserModel> login({required String email, required String password});

  /// Demo-only sign-in as the seeded sample donor. Reached only from the
  /// separate "Demo preview" entry (and tests), never from the login
  /// form. Performs no credential check by design (DEC-18 interim).
  UserModel loginAsSampleDonor();

  /// Demo-only sign-in as the seeded sample NGO (Iqtedar NGO).
  UserModel loginAsSampleNgo();

  /// Demo-only sign-in as the seeded sample Admin.
  UserModel loginAsSampleAdmin();

  /// Ends the session.
  Future<void> logout();

  /// Sends a verification email to the signed-in user (FR-03, Phase 3).
  /// Called after registration and again from the resend action.
  /// Throws [StateError] when nobody is signed in.
  Future<void> sendEmailVerification();

  /// Sends a password-reset email to [email] (FR-03, Phase 3). Never
  /// reveals whether the email is registered: an unknown email
  /// succeeds exactly like a known one (FR-09). Throws
  /// [AccountFieldError] for a malformed email address.
  Future<void> sendPasswordResetEmail(String email);

  /// Re-reads the signed-in user's verification state from the server
  /// and returns the updated user (FR-03, Phase 3). The refreshed
  /// [UserModel.emailVerified] is emitted on [authStateChanges], so
  /// the verification banner and the NGO request guard see it without
  /// a re-login. Returns null when nobody is signed in. Never signs
  /// the user out.
  Future<UserModel?> refreshCurrentUser();

  /// Updates the signed-in user's own name and phone. The email, role,
  /// account status and ID cannot change here.
  UserModel updateProfile({required String name, required String phone});

  /// Replaces a stored record wholesale by ID. The ID, email, role,
  /// account status, NGO verification status and email-verification
  /// flag of the stored record cannot change through this method —
  /// [checkUpdateAllowed] enforces that (SRS §8.3: no client path
  /// may grant itself a role, unsuspend itself, or verify itself).
  /// Only profile fields may change. Admin and verification workflow
  /// changes to status/verification go through [updateTrustedFields],
  /// never here. Throws [StateError] when the ID is unknown.
  UserModel updateUser(UserModel user);

  /// Applies a record change that touches server-owned fields
  /// (account status or NGO verification status). Only the guarded
  /// admin and verification workflow methods may call it
  /// ([DonorState.suspendUser] / `activateUser`,
  /// `reviewNgoVerification`, `submitVerification`) — never a
  /// profile-edit screen and never a user on their own record
  /// outside those workflows. [checkTrustedUpdateAllowed] still
  /// refuses ID, email, role and email-verification changes: a role
  /// change has no client path at all (DEC-10).
  ///
  /// What it persists depends on the implementation: the test fake
  /// stores the record; the Firebase implementation updates the
  /// session record only — the durable write belongs to the Cloud
  /// Functions, which are not deployed until Blaze billing is
  /// approved (DEC-05). Throws [StateError] when the ID is unknown.
  UserModel updateTrustedFields(UserModel user);

  /// Looks up an account by ID, or null when unknown.
  UserModel? getUserById(String id);

  /// Updates the signed-in NGO's organisation profile. Only an NGO may
  /// call it; it never changes verification status.
  UserModel updateNgoProfile({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
  });

  /// Adds a user directly to the store. Used for admin creation:
  /// [register] cannot create Admin accounts, so
  /// [DonorState.createAdminAccount] adds the new admin here after its
  /// own guards (admin-only, duplicate email, min-8 password). The
  /// [password] is the new account's credential: the Firebase
  /// implementation creates the Firebase Auth user with it, the fake
  /// stores it as the test credential. Returns the stored record — the
  /// Firebase implementation replaces the caller's ID with the Firebase
  /// UID, which is the stable user ID.
  Future<UserModel> addUser(UserModel user, {required String password});

  // ------------------------------------------------------------------
  // Shared validation and guards. Both implementations call these so
  // the rules — and the messages — agree whichever repository is in use.
  // ------------------------------------------------------------------

  /// Shared registration validation (SRS FR-01 / FR-09): every field is
  /// checked here, not only in the form. Throws [AccountFieldError]
  /// naming the field, or [ArgumentError] for the Admin role. Returns
  /// the normalised (trimmed, lower-cased) email. Nothing is stored
  /// unless every check passes.
  static String validateRegistration({
    required String name,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  }) {
    if (role == UserRole.admin) {
      throw ArgumentError('Only Donor and NGO accounts can register publicly.');
    }
    final ngo = role == UserRole.ngo;
    void check(AccountField field, String? error) {
      if (error != null) throw AccountFieldError(field, error);
    }

    check(
      AccountField.name,
      Validators.validateAccountName(
        name,
        label: ngo ? 'organisation name' : 'full name',
      ),
    );
    final cleanEmail = email.trim().toLowerCase();
    check(AccountField.email, Validators.validateEmail(cleanEmail));
    // An NGO needs a contact phone for pickup coordination; for a donor
    // it is optional but must be valid when given.
    check(
      AccountField.phone,
      ngo
          ? Validators.validatePhoneNumber(phone)
          : Validators.validateOptionalPhone(phone),
    );
    check(
      AccountField.password,
      Validators.validateNewPassword(
        password,
        ngo ? Validators.ngoMinPassword : Validators.donorMinPassword,
      ),
    );
    return cleanEmail;
  }

  /// Shared profile-update validation for the signed-in user's own name
  /// and phone. Throws [AccountFieldError] naming the field.
  static void validateProfileUpdate({
    required String name,
    required String phone,
  }) {
    final nameError = Validators.validateAccountName(name, label: 'full name');
    if (nameError != null) {
      throw AccountFieldError(AccountField.name, nameError);
    }
    final phoneError = Validators.validateOptionalPhone(phone);
    if (phoneError != null) {
      throw AccountFieldError(AccountField.phone, phoneError);
    }
  }

  /// Shared NGO-profile validation. Throws [StateError] with a
  /// user-readable message, matching the existing behaviour.
  static void validateNgoProfileUpdate({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
  }) {
    if (fullName.trim().isEmpty) {
      throw StateError('NGO name is required.');
    }
    if (workingArea.trim().isEmpty) {
      throw StateError('Working area or city is required.');
    }
    if (description.trim().length > 300) {
      throw StateError('Description must be 300 characters or fewer.');
    }
  }

  /// The [updateUser] guard (SRS §8.3): the stored record's ID, email,
  /// role, account status, NGO verification status and
  /// email-verification flag cannot change. Only profile fields may
  /// change through [updateUser]; everything else goes through the
  /// dedicated methods ([updateTrustedFields] for the guarded admin
  /// and verification workflows, trusted Functions for the durable
  /// write). [emailVerified] is read from Firebase only (Phase 3:
  /// `reload()`), never written by client code. Throws
  /// [ArgumentError] on a forbidden change.
  static void checkUpdateAllowed({
    required UserModel existing,
    required UserModel updated,
  }) {
    if (updated.id != existing.id ||
        updated.email.toLowerCase() != existing.email.toLowerCase() ||
        updated.role != existing.role ||
        updated.status != existing.status ||
        updated.verificationStatus != existing.verificationStatus ||
        updated.emailVerified != existing.emailVerified) {
      throw ArgumentError(
        'Email, role, account status, NGO verification and email '
        'verification cannot be changed through updateUser.',
      );
    }
  }

  /// The [updateTrustedFields] guard (SRS §8.3): the guarded admin
  /// and verification workflows may change account status and NGO
  /// verification status, but ID, email, role and the
  /// email-verification flag still cannot change through any client
  /// path — a role change belongs to trusted provisioning only
  /// (DEC-10). Throws [ArgumentError] on a forbidden change.
  static void checkTrustedUpdateAllowed({
    required UserModel existing,
    required UserModel updated,
  }) {
    if (updated.id != existing.id ||
        updated.email.toLowerCase() != existing.email.toLowerCase() ||
        updated.role != existing.role ||
        updated.emailVerified != existing.emailVerified) {
      throw ArgumentError(
        'Email, role and email verification cannot be changed '
        'through updateTrustedFields.',
      );
    }
  }

  /// Whether [email] looks like an email address (same rule the form
  /// uses).
  static bool isValidEmail(String email) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim());
  }
}
