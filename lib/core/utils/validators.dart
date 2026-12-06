/// Input validation and formatting helpers for Phase 2 auth, profile, and addresses.
class Validators {
  const Validators._();

  static final RegExp _indianTenDigit = RegExp(r'^[6-9]\d{9}$');
  static final RegExp _sixDigitOtp = RegExp(r'^\d{6}$');
  static final RegExp _sixDigitPin = RegExp(r'^\d{6}$');

  /// Normalizes an Indian mobile number to E.164 (`+91XXXXXXXXXX`).
  /// Returns `null` if invalid.
  static String? normalizeIndianPhone(String? raw) {
    if (raw == null) return null;
    final digitsOnly = raw.replaceAll(RegExp(r'[\s\-()]'), '');
    if (digitsOnly.startsWith('+91')) {
      final local = digitsOnly.substring(3);
      return _indianTenDigit.hasMatch(local) ? '+91$local' : null;
    }
    if (digitsOnly.startsWith('91') && digitsOnly.length == 12) {
      final local = digitsOnly.substring(2);
      return _indianTenDigit.hasMatch(local) ? '+91$local' : null;
    }
    if (_indianTenDigit.hasMatch(digitsOnly)) {
      return '+91$digitsOnly';
    }
    return null;
  }

  static String? validateIndianPhone(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Mobile number is required.';
    }
    if (normalizeIndianPhone(value) == null) {
      return 'Enter a valid 10-digit Indian mobile number.';
    }
    return null;
  }

  static String? validateOtp(String? value) {
    final trimmed = value?.trim() ?? '';
    if (!_sixDigitOtp.hasMatch(trimmed)) {
      return 'Enter the 6-digit OTP.';
    }
    return null;
  }

  static String? validateFullName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length < 2) {
      return 'Enter your full name (at least 2 characters).';
    }
    return null;
  }

  static String? validateRequired(String? value, String fieldLabel) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldLabel is required.';
    }
    return null;
  }

  static String? validatePostalCode(String? value) {
    final trimmed = value?.trim() ?? '';
    if (!_sixDigitPin.hasMatch(trimmed)) {
      return 'Enter a valid 6-digit PIN code.';
    }
    return null;
  }
}
