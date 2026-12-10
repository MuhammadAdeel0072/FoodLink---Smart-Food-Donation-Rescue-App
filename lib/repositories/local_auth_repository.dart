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

/// Abstract contract for prototype authentication.
///
/// Phase 2 replaces [InMemoryLocalAuthRepository] with a Firebase
/// Authentication repository implementing this same contract, so UI
/// code does not need to change.
abstract class LocalAuthRepository {
  UserModel? get currentUser;

  /// All signed-in accounts (all roles). Needed for Admin counts and
  /// for looking up the NGO behind a pickup request.
  List<UserModel> get users;

  UserModel register({
    required String name,
    required String email,
    required String phone,
    required String password,
    UserRole role = UserRole.donor,
    String? donorType,
  });

  UserModel login({required String email, required String password});

  /// Demo-only sign-in as the seeded sample donor. Reached only from the
  /// separate "Demo preview" entry (and tests), never from the login
  /// form.
  UserModel loginAsSampleDonor();

  /// Demo-only sign-in as the seeded sample NGO (Iqtedar NGO).
  UserModel loginAsSampleNgo();

  /// Demo-only sign-in as the seeded sample Admin.
  UserModel loginAsSampleAdmin();

  void logout();

  UserModel updateProfile({required String name, required String phone});

  UserModel updateUser(UserModel user);

  UserModel? getUserById(String id);

  UserModel updateNgoProfile({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
  });

  /// Adds a user directly to the store. Used for admin creation:
  /// register() cannot create Admin accounts, so
  /// [DonorState.createAdminAccount] adds the new admin here after
  /// its own guards (admin-only, duplicate email, min-8 password).
  void addUser(UserModel user);
}

/// In-memory prototype implementation. Data lives only for the
/// lifetime of the app run — it does NOT persist after restart.
class InMemoryLocalAuthRepository implements LocalAuthRepository {
  InMemoryLocalAuthRepository({List<UserModel>? seedUsers})
    : _users = List<UserModel>.from(seedUsers ?? _sampleUsers());

  static List<UserModel> _sampleUsers() {
    return const <UserModel>[
      UserModel(
        id: 'donor-1',
        name: 'Adeel Khan',
        email: 'adeel@foodlink.demo',
        phone: '0300-1234567',
        role: 'Donor',
        password: 'demo1234',
        isSampleAccount: true,
      ),
      UserModel(
        id: 'ngo-1',
        name: 'Community Kitchen',
        email: 'community@foodlink.demo',
        officialEmail: 'community@foodlink.demo',
        phone: '0301-1111111',
        role: 'NGO',
        password: 'demo1234',
        isSampleAccount: true,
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
        password: 'demo1234',
        isSampleAccount: true,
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
        password: 'demo1234',
        isSampleAccount: true,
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
        password: 'Pass1234',
        isSampleAccount: true,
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
        password: 'Admin@12345',
        isSampleAccount: true,
      ),
    ];
  }

  final List<UserModel> _users;
  UserModel? _currentUser;

  @override
  UserModel? get currentUser => _currentUser;

  @override
  List<UserModel> get users => List<UserModel>.unmodifiable(_users);

  /// Shown when a registration email is already taken. It does not say
  /// whose account it is or anything about it (FR-09).
  static const String duplicateEmailMessage =
      'This email cannot be used for a new account. If you already have '
      'a FoodLink account, log in instead.';

  int _idSeq = 0;

  static bool isValidEmail(String email) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim());
  }

  @override
  UserModel register({
    required String name,
    required String email,
    required String phone,
    required String password,
    UserRole role = UserRole.donor,
    String? donorType,
  }) {
    if (role == UserRole.admin) {
      throw ArgumentError('Only Donor and NGO accounts can register publicly.');
    }
    // SRS FR-01 / FR-09: every field is checked here, not only in the
    // form, and each error names the field it belongs to. Nothing is
    // stored unless every check passes.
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
    if (_users.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw AccountFieldError(AccountField.email, duplicateEmailMessage);
    }
    final prefix = ngo ? 'ngo' : 'donor';
    // A sequence number keeps IDs unique even for two registrations in
    // the same millisecond.
    _idSeq++;
    final user = UserModel(
      id: '$prefix-${DateTime.now().millisecondsSinceEpoch}-$_idSeq',
      name: name.trim(),
      email: cleanEmail,
      phone: phone.trim(),
      role: role.label,
      password: password,
      donorType: donorType ?? 'Household',
    );
    _users.add(user);
    _currentUser = user;
    return user;
  }

  @override
  UserModel login({required String email, required String password}) {
    final cleanEmail = email.trim().toLowerCase();
    final user = _users.where((u) => u.email.toLowerCase() == cleanEmail);
    if (user.isEmpty || user.first.password != password) {
      throw ArgumentError('Incorrect email or password.');
    }
    if (user.first.status == AccountStatus.suspended) {
      throw ArgumentError('This account is suspended.');
    }
    _currentUser = user.first;
    return user.first;
  }

  UserModel _loginAsSample(String id) {
    // Looked up by the seeded ID. The user-facing Demo preview
    // (DonorState.startDemoPreview) additionally refuses any account that
    // is not flagged as a sample account, so it can never open a
    // registered account.
    final user = _users.firstWhere(
      (u) => u.id == id,
      orElse: () => throw StateError('The demo preview is not available.'),
    );
    // No suspension check here on purpose: tests use these to put a
    // suspended session in place and prove the state guards reject it.
    // The user-facing Demo preview checks suspension itself
    // (DonorState.startDemoPreview).
    _currentUser = user;
    return user;
  }

  @override
  UserModel loginAsSampleDonor() => _loginAsSample('donor-1');

  @override
  UserModel loginAsSampleNgo() => _loginAsSample('ngo-iqtedar');

  @override
  UserModel loginAsSampleAdmin() => _loginAsSample('admin-1');

  @override
  void addUser(UserModel user) {
    if (_users.any((u) => u.email.toLowerCase() == user.email.toLowerCase())) {
      throw StateError('An account with this email already exists.');
    }
    _users.add(user);
  }

  @override
  void logout() {
    _currentUser = null;
  }

  @override
  UserModel updateProfile({required String name, required String phone}) {
    final user = _currentUser;
    if (user == null) {
      throw StateError('No user is signed in.');
    }
    final nameError = Validators.validateAccountName(name, label: 'full name');
    if (nameError != null) {
      throw AccountFieldError(AccountField.name, nameError);
    }
    final phoneError = Validators.validateOptionalPhone(phone);
    if (phoneError != null) {
      throw AccountFieldError(AccountField.phone, phoneError);
    }
    final updated = user.copyWith(name: name.trim(), phone: phone.trim());
    final index = _users.indexWhere((u) => u.id == user.id);
    if (index >= 0) {
      _users[index] = updated;
    }
    _currentUser = updated;
    return updated;
  }

  @override
  UserModel updateUser(UserModel user) {
    final index = _users.indexWhere((u) => u.id == user.id);
    if (index < 0) {
      throw StateError('User not found.');
    }
    _users[index] = user;
    if (_currentUser?.id == user.id) {
      _currentUser = user;
    }
    return user;
  }

  @override
  UserModel? getUserById(String id) {
    final matches = _users.where((u) => u.id == id);
    return matches.isEmpty ? null : matches.first;
  }

  @override
  UserModel updateNgoProfile({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
  }) {
    final user = _currentUser;
    if (user == null || user.role != 'NGO') {
      throw StateError('Please sign in with an NGO account.');
    }
    if (fullName.trim().isEmpty) {
      throw StateError('NGO name is required.');
    }
    if (workingArea.trim().isEmpty) {
      throw StateError('Working area or city is required.');
    }
    if (description.trim().length > 300) {
      throw StateError('Description must be 300 characters or fewer.');
    }
    final updated = user.copyWith(
      name: fullName.trim(),
      ngoDescription: description.trim(),
      workingArea: workingArea.trim(),
      communitiesServed: communitiesServed.trim(),
    );
    final index = _users.indexWhere((u) => u.id == user.id);
    if (index >= 0) {
      _users[index] = updated;
    }
    _currentUser = updated;
    return updated;
  }
}
