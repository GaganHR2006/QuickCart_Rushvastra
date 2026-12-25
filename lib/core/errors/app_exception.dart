import 'dart:async';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Typed application failures with user-safe messages (no PII or raw SDK details).
sealed class AppException implements Exception {
  const AppException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AuthFailure extends AppException {
  const AuthFailure(super.message);
}

class InvalidOtpFailure extends AppException {
  const InvalidOtpFailure([
    super.message =
        'Invalid or expired OTP. Please check the code and try again.',
  ]);
}

class PermissionFailure extends AppException {
  const PermissionFailure([
    super.message = 'You do not have permission for this action.',
  ]);
}

class MediaPermissionFailure extends AppException {
  const MediaPermissionFailure(super.message);
}

class NetworkFailure extends AppException {
  const NetworkFailure(super.message);
}

class ValidationFailure extends AppException {
  const ValidationFailure(super.message);
}

class ConflictFailure extends AppException {
  const ConflictFailure(super.message);
}

class CartStoreConflictException extends AppException {
  const CartStoreConflictException({
    required this.existingStoreId,
    required this.requestedStoreId,
  }) : super(
          'Your cart has items from another store. Start a new cart to add this item?',
        );

  final String existingStoreId;
  final String requestedStoreId;
}

class CancelledFailure extends AppException {
  const CancelledFailure([super.message = 'Action was cancelled.']);
}

class UnexpectedFailure extends AppException {
  const UnexpectedFailure([
    super.message = 'Something went wrong. Please try again.',
  ]);
}

/// Maps SDK and platform exceptions to safe, non-PII user messages.
/// Never forwards raw Supabase `AuthException.message` strings to the UI.
class ErrorMapper {
  const ErrorMapper._();

  static AppException map(Object error) {
    if (error is AppException) return error;

    if (error is SocketException || error is TimeoutException) {
      return const NetworkFailure(
        'Network connection unavailable. Check your internet and try again.',
      );
    }

    if (error is GoogleSignInException) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return const CancelledFailure('Google sign-in was cancelled.');
      }
      return const AuthFailure(
        'Google sign-in could not be completed. Please try again.',
      );
    }

    if (error is AuthException) {
      // Provider details can include words like "invalid token" even when
      // the user hasn't received a code. Trust the Auth error code first.
      switch (error.code) {
        case 'sms_send_failed':
          return const AuthFailure(
            'We couldn’t send your verification SMS. Please try again later.',
          );
        case 'phone_provider_disabled':
          return const AuthFailure(
            'Phone sign-in is currently unavailable. Please try again later.',
          );
        case 'over_sms_send_rate_limit':
        case 'over_request_rate_limit':
          return const AuthFailure(
            'Too many attempts. Please wait a moment before trying again.',
          );
        case 'otp_expired':
          return const InvalidOtpFailure();
      }
      final msg = error.message.toLowerCase();
      // GoTrue wraps TLS failures that happen before Auth receives a request.
      if (error is AuthRetryableFetchException &&
          error.statusCode == null &&
          msg.contains('certificate_verify_failed') &&
          (msg.contains('not yet valid') || msg.contains('expired'))) {
        return const NetworkFailure(
          'Couldn’t connect securely. Check your device’s date and time, '
          'then try again.',
        );
      }
      if ((msg.contains('invalid') && msg.contains('otp')) ||
          msg.contains('token has expired') ||
          msg.contains('invalid token') ||
          msg.contains('otp_expired')) {
        return const InvalidOtpFailure();
      }
      if (msg.contains('rate limit') || msg.contains('too many')) {
        return const AuthFailure(
          'Too many attempts. Please wait a moment before trying again.',
        );
      }
      if (msg.contains('network') || msg.contains('socket')) {
        return const NetworkFailure(
          'Network error during authentication. Please try again.',
        );
      }
      if (msg.contains('phone') &&
          (msg.contains('already') || msg.contains('registered'))) {
        return const ConflictFailure(
          'This phone number is already associated with another account. '
          'Please sign in with that account instead.',
        );
      }
      return const AuthFailure(
        'Authentication could not be completed. Please try again.',
      );
    }

    if (error is PostgrestException) {
      if (error.code == '23505') {
        if (error.message.toLowerCase().contains('phone')) {
          return const ConflictFailure(
            'This phone number is already linked to another account. '
            'Accounts are not linked automatically.',
          );
        }
        return const ConflictFailure('A conflicting record already exists.');
      }
      if (error.code == '42501') {
        return const PermissionFailure();
      }
      if (error.code == '22023' && error.message.trim().isNotEmpty) {
        return ValidationFailure(error.message.trim());
      }
      return const UnexpectedFailure(
        'Unable to save changes right now. Please try again.',
      );
    }

    return const UnexpectedFailure();
  }
}
