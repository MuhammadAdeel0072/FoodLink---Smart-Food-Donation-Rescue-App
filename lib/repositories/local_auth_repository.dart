import '../models/user_model.dart';
import '../models/user_role.dart';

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

  /// Demo-only login for the seeded sample donor. Used by the
  /// "View Demo" button so the old preview flow keeps working.
  UserModel loginAsSampleDonor();

  /// Demo-only login for the seeded sample NGO (iqtedarNGO).
  UserModel loginAsSampleNgo();

  /// Demo-only login for the seeded sample Admin.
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
      ),
      UserModel(
        id: 'ngo-1',
        name: 'Community Kitchen',
        email: 'community@foodlink.demo',
        officialEmail: 'community@foodlink.demo',
        phone: '0301-1111111',
        role: 'NGO',
        password: 'demo1234',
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
      ),
    ];
  }

  final List<UserModel> _users;
  UserModel? _currentUser;

  @override
  UserModel? get currentUser => _currentUser;

  @override
  List<UserModel> get users => List<UserModel>.unmodifiable(_users);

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
    final cleanEmail = email.trim().toLowerCase();
    if (name.trim().isEmpty) {
      throw ArgumentError('Please enter your full name.');
    }
    if (!isValidEmail(cleanEmail)) {
      throw ArgumentError('Please enter a valid email address.');
    }
    final minPassword = role == UserRole.ngo ? 8 : 6;
    if (password.length < minPassword) {
      throw ArgumentError('Password must be at least $minPassword characters.');
    }
    if (_users.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw ArgumentError('An account with this email already exists.');
    }
    final prefix = role == UserRole.ngo ? 'ngo' : 'donor';
    final user = UserModel(
      id: '$prefix-${DateTime.now().millisecondsSinceEpoch}',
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
    final user = _users.where(
      (u) => u.email.toLowerCase() == cleanEmail,
    );
    if (user.isEmpty || user.first.password != password) {
      throw ArgumentError('Incorrect email or password.');
    }
    if (user.first.status == AccountStatus.suspended) {
      throw ArgumentError('This account is suspended.');
    }
    _currentUser = user.first;
    return user.first;
  }

  @override
  UserModel loginAsSampleDonor() {
    final user = _users.firstWhere((u) => u.id == 'donor-1');
    _currentUser = user;
    return user;
  }

  @override
  UserModel loginAsSampleNgo() {
    final user = _users.firstWhere((u) => u.id == 'ngo-iqtedar');
    _currentUser = user;
    return user;
  }

  @override
  UserModel loginAsSampleAdmin() {
    final user = _users.firstWhere((u) => u.id == 'admin-1');
    _currentUser = user;
    return user;
  }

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
    if (name.trim().isEmpty) {
      throw ArgumentError('Please enter your full name.');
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
