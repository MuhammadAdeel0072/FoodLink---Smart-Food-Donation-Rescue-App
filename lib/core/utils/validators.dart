class Validators {
  static String? validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email is required.';
    }

    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(value.trim())) {
      return 'Please enter a valid email address.';
    }

    return null;
  }

  static String? validatePassword(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Password is required.';
    }
    if (value.length < 8) {
      return 'Password must be at least 8 characters.';
    }
    return null;
  }

  static String? validatePasswordMin(String? value, int min) {
    if (value == null || value.trim().isEmpty) {
      return 'Password is required.';
    }
    if (value.length < min) {
      return 'Password must be at least $min characters.';
    }
    return null;
  }

  static String? validatePhoneNumber(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Phone number is required.';
    }

    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10 || digits.length > 15) {
      return 'Enter a valid phone number.';
    }

    return null;
  }

  static String? validatePositiveFiniteNumber(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Quantity is required.';
    }

    final parsed = num.tryParse(value.trim());
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      return 'Must be greater than zero.';
    }

    return null;
  }

  static String? validateRequired(String? value, String label) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required.';
    }
    return null;
  }

  // ------------------------------------------------------------------
  // Account fields (SRS FR-01, FR-06, FR-09). The same functions are
  // used by the forms (messages beside the field) and by the auth
  // repository / state (which re-check everything), so the wording is
  // identical in both places. This is client-side validation only; the
  // Firebase phase must repeat it on the server.
  // ------------------------------------------------------------------

  static const int maxNameLength = 80;
  static const int donorMinPassword = 6;
  static const int ngoMinPassword = 8;

  /// Name of a person or organisation: required, at most 80 characters.
  static String? validateAccountName(String? value, {String label = 'name'}) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Please enter your $label.';
    if (v.length < 2) return 'The $label must be at least 2 characters.';
    if (v.length > maxNameLength) {
      return 'The $label must be $maxNameLength characters or fewer.';
    }
    return null;
  }

  /// A phone number that may be left empty but must be valid when given.
  static String? validateOptionalPhone(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return validatePhoneNumber(value);
  }

  /// A new password: minimum length, at least one letter and one number,
  /// and no leading or trailing spaces.
  static String? validateNewPassword(String? value, int min) {
    final v = value ?? '';
    if (v.trim().isEmpty) return 'Password is required.';
    if (v.length < min) return 'Password must be at least $min characters.';
    if (v.trim() != v) {
      return 'Password cannot start or end with a space.';
    }
    if (!RegExp(r'[A-Za-z]').hasMatch(v) || !RegExp(r'[0-9]').hasMatch(v)) {
      return 'Password must include at least one letter and one number.';
    }
    return null;
  }
}
