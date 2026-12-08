import '../models/user_model.dart';

/// Abstract contract for prototype authentication.
///
/// Phase 2 replaces [InMemoryLocalAuthRepository] with a Firebase
/// Authentication repository implementing this same contract, so UI
/// code does not need to change.
abstract class LocalAuthRepository {
  UserModel? get currentUser;

  UserModel register({
    required String name,
    required String email,
    required String phone,
    required String password,
  });

  UserModel login({required String email, required String password});

  /// Demo-only login for the seeded sample donor. Used by the
  /// "View Demo" button so the old preview flow keeps working.
  UserModel loginAsSampleDonor();

  void logout();

  UserModel updateProfile({required String name, required String phone});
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
        phone: '0301-1111111',
        role: 'NGO',
        password: 'demo1234',
      ),
      UserModel(
        id: 'ngo-2',
        name: 'Hope Foundation',
        email: 'hope@foodlink.demo',
        phone: '0302-2222222',
        role: 'NGO',
        password: 'demo1234',
      ),
      UserModel(
        id: 'ngo-3',
        name: 'City Food Bank',
        email: 'cityfood@foodlink.demo',
        phone: '0303-3333333',
        role: 'NGO',
        password: 'demo1234',
      ),
    ];
  }

  final List<UserModel> _users;
  UserModel? _currentUser;

  @override
  UserModel? get currentUser => _currentUser;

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
  }) {
    final cleanEmail = email.trim().toLowerCase();
    if (name.trim().isEmpty) {
      throw ArgumentError('Please enter your full name.');
    }
    if (!isValidEmail(cleanEmail)) {
      throw ArgumentError('Please enter a valid email address.');
    }
    if (password.length < 6) {
      throw ArgumentError('Password must be at least 6 characters.');
    }
    if (_users.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw ArgumentError('An account with this email already exists.');
    }
    final user = UserModel(
      id: 'donor-${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      email: cleanEmail,
      phone: phone.trim(),
      role: 'Donor',
      password: password,
    );
    _users.add(user);
    _currentUser = user;
    return user;
  }

  @override
  UserModel login({required String email, required String password}) {
    final cleanEmail = email.trim().toLowerCase();
    final user = _users.where(
      (u) => u.email.toLowerCase() == cleanEmail && u.role == 'Donor',
    );
    if (user.isEmpty || user.first.password != password) {
      throw ArgumentError('Incorrect email or password for a donor account.');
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
  void logout() {
    _currentUser = null;
  }

  @override
  UserModel updateProfile({required String name, required String phone}) {
    final user = _currentUser;
    if (user == null) {
      throw StateError('No donor is signed in.');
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
}
