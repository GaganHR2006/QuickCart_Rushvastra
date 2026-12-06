import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import 'auth_providers.dart';

class OtpVerificationScreen extends ConsumerStatefulWidget {
  const OtpVerificationScreen({
    super.key,
    required this.e164Phone,
    this.cooldownSeconds = 30,
  });

  final String e164Phone;
  final int cooldownSeconds;

  @override
  ConsumerState<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();
  Timer? _timer;
  late int _secondsRemaining;

  @override
  void initState() {
    super.initState();
    _secondsRemaining = widget.cooldownSeconds;
    _startCooldown();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsRemaining = widget.cooldownSeconds);
    if (widget.cooldownSeconds <= 0) return;

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        setState(() => _secondsRemaining = 0);
      } else {
        setState(() => _secondsRemaining -= 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  String _maskedPhone(String phone) {
    if (phone.length < 4) return 'your mobile number';
    return 'ending in ${phone.substring(phone.length - 4)}';
  }

  Future<void> _verifyOtp() async {
    ref.read(authControllerProvider.notifier).clearError();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    await ref.read(authControllerProvider.notifier).verifyPhoneOtp(
          e164Phone: widget.e164Phone,
          token: _otpController.text.trim(),
        );
  }

  Future<void> _resendOtp() async {
    if (_secondsRemaining > 0) return;
    ref.read(authControllerProvider.notifier).clearError();
    final ok = await ref
        .read(authControllerProvider.notifier)
        .sendPhoneOtp(widget.e164Phone);
    if (ok && mounted) {
      _startCooldown();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isLoading = authState.isLoading;
    final errorMessage = authState.hasError ? authState.error.toString() : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Verify OTP')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Enter verification code',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Sent to mobile number ${_maskedPhone(widget.e164Phone)}.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('otp_code_field'),
                  controller: _otpController,
                  enabled: !isLoading,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(
                    labelText: '6-digit OTP',
                    hintText: '123456',
                  ),
                  validator: Validators.validateOtp,
                ),
                const SizedBox(height: AppSpacing.md),
                if (errorMessage != null) ...[
                  Text(
                    errorMessage,
                    key: const Key('otp_error_text'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                ElevatedButton(
                  key: const Key('otp_verify_button'),
                  onPressed: isLoading ? null : _verifyOtp,
                  child: isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Verify & Continue'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextButton(
                  key: const Key('otp_resend_button'),
                  onPressed:
                      (isLoading || _secondsRemaining > 0) ? null : _resendOtp,
                  child: Text(
                    _secondsRemaining > 0
                        ? 'Resend OTP in ${_secondsRemaining}s'
                        : 'Resend OTP',
                  ),
                ),
                TextButton(
                  onPressed: isLoading ? null : () => context.pop(),
                  child: const Text('Change mobile number'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
