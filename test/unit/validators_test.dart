import 'package:flutter_test/flutter_test.dart';
import 'package:quickcart/core/utils/validators.dart';

void main() {
  group('Validators.normalizeIndianPhone', () {
    test('normalizes 10-digit Indian mobile number to +91 E.164', () {
      expect(Validators.normalizeIndianPhone('9876543210'), '+919876543210');
      expect(Validators.normalizeIndianPhone(' 98765 43210 '), '+919876543210');
      expect(Validators.normalizeIndianPhone('+919876543210'), '+919876543210');
    });

    test('rejects invalid phone numbers', () {
      expect(Validators.normalizeIndianPhone('1234567890'), isNull);
      expect(Validators.normalizeIndianPhone('98765'), isNull);
      expect(Validators.normalizeIndianPhone(''), isNull);
    });
  });

  group('Validators.validateOtp', () {
    test('accepts 6 digits and rejects shorter/non-numeric', () {
      expect(Validators.validateOtp('123456'), isNull);
      expect(Validators.validateOtp('12345'), isNotNull);
      expect(Validators.validateOtp('12ab56'), isNotNull);
    });
  });

  group('Address & Profile validators', () {
    test('validates full name, required fields, and 6-digit PIN code', () {
      expect(Validators.validateFullName('A'), isNotNull);
      expect(Validators.validateFullName('Aarav Sharma'), isNull);
      expect(Validators.validateRequired('', 'City'), isNotNull);
      expect(Validators.validateRequired('Bengaluru', 'City'), isNull);
      expect(Validators.validatePostalCode('560038'), isNull);
      expect(Validators.validatePostalCode('5600'), isNotNull);
    });
  });
}
