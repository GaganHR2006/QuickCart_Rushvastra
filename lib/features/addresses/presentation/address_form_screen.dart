import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../domain/address.dart';
import 'address_providers.dart';

class AddressFormScreen extends ConsumerStatefulWidget {
  const AddressFormScreen({
    super.key,
    this.existingAddress,
    this.isOnboarding = false,
  });

  final Address? existingAddress;
  final bool isOnboarding;

  @override
  ConsumerState<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends ConsumerState<AddressFormScreen> {
  final _formKey = GlobalKey<FormState>();

  late String _label;
  late final TextEditingController _recipientController;
  late final TextEditingController _phoneController;
  late final TextEditingController _houseController;
  late final TextEditingController _streetController;
  late final TextEditingController _localityController;
  late final TextEditingController _cityController;
  late final TextEditingController _stateController;
  late final TextEditingController _postalCodeController;
  late final TextEditingController _instructionsController;

  double? _latitude;
  double? _longitude;
  late bool _isDefault;
  bool _isSaving = false;
  bool _isLocating = false;
  String? _errorMessage;
  String? _locationNotice;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingAddress;
    _label = existing?.label ?? 'Home';
    _recipientController =
        TextEditingController(text: existing?.recipientName ?? '');
    _phoneController = TextEditingController(
      text: existing?.phone.replaceFirst('+91', '') ?? '',
    );
    _houseController =
        TextEditingController(text: existing?.houseDetails ?? '');
    _streetController = TextEditingController(text: existing?.street ?? '');
    _localityController =
        TextEditingController(text: existing?.locality ?? '');
    _cityController = TextEditingController(text: existing?.city ?? '');
    _stateController = TextEditingController(text: existing?.state ?? '');
    _postalCodeController =
        TextEditingController(text: existing?.postalCode ?? '');
    _instructionsController =
        TextEditingController(text: existing?.deliveryInstructions ?? '');
    _latitude = existing?.latitude;
    _longitude = existing?.longitude;
    final hasNoSavedAddresses =
        ref.read(addressesProvider).value?.isEmpty ?? false;
    _isDefault =
        existing?.isDefault ?? (widget.isOnboarding || hasNoSavedAddresses);
  }

  @override
  void dispose() {
    _recipientController.dispose();
    _phoneController.dispose();
    _houseController.dispose();
    _streetController.dispose();
    _localityController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _postalCodeController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  Future<void> _detectLocation() async {
    setState(() {
      _isLocating = true;
      _locationNotice = null;
      _errorMessage = null;
    });

    try {
      final coords =
          await ref.read(locationServiceProvider).getCurrentCoordinates();
      if (!mounted) return;
      setState(() {
        _latitude = coords.latitude;
        _longitude = coords.longitude;
        _locationNotice =
            'Location captured (${coords.latitude.toStringAsFixed(4)}, '
            '${coords.longitude.toStringAsFixed(4)}).';
      });
    } catch (error) {
      if (mounted) {
        setState(() => _locationNotice = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _isLocating = false);
      }
    }
  }

  Future<void> _saveAddress() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final normalizedPhone =
        Validators.normalizeIndianPhone(_phoneController.text);
    if (normalizedPhone == null) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    final draft = AddressDraft(
      label: _label,
      recipientName: _recipientController.text,
      phone: normalizedPhone,
      houseDetails: _houseController.text,
      street: _streetController.text,
      locality: _localityController.text,
      city: _cityController.text,
      state: _stateController.text,
      postalCode: _postalCodeController.text,
      latitude: _latitude,
      longitude: _longitude,
      deliveryInstructions: _instructionsController.text,
      isDefault: _isDefault,
    );

    try {
      final repo = ref.read(addressRepositoryProvider);
      if (widget.existingAddress == null) {
        await repo.addAddress(draft);
      } else {
        await repo.updateAddress(
          addressId: widget.existingAddress!.id,
          draft: draft,
        );
      }
      if (!mounted) return;
      ref.invalidate(addressesProvider);
      if (!widget.isOnboarding) {
        context.pop();
      }
    } catch (error) {
      if (mounted) {
        ref.invalidate(addressesProvider);
        setState(() => _errorMessage = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingAddress != null;
    final title = widget.isOnboarding
        ? 'Add Delivery Address'
        : isEdit
            ? 'Edit Address'
            : 'New Address';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: widget.isOnboarding
            ? [
                TextButton(
                  onPressed: _isSaving
                      ? null
                      : () =>
                          ref.read(authControllerProvider.notifier).signOut(),
                  child: const Text('Log out'),
                ),
              ]
            : null,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  key: const Key('address_use_location_button'),
                  onPressed: (_isLocating || _isSaving) ? null : _detectLocation,
                  icon: _isLocating
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                  label: const Text('Use Current Location (Optional)'),
                ),
                if (_locationNotice != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _locationNotice!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: ['Home', 'Work', 'Other'].map((label) {
                    return ChoiceChip(
                      label: Text(label),
                      selected: _label == label,
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _label = label),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('address_recipient_field'),
                  controller: _recipientController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(labelText: 'Recipient Name'),
                  validator: (v) =>
                      Validators.validateRequired(v, 'Recipient name'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('address_phone_field'),
                  controller: _phoneController,
                  enabled: !_isSaving,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Contact Phone',
                    prefixText: '+91 ',
                  ),
                  validator: Validators.validateIndianPhone,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('address_house_field'),
                  controller: _houseController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(
                    labelText: 'House / Flat / Building',
                  ),
                  validator: (v) =>
                      Validators.validateRequired(v, 'House details'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('address_street_field'),
                  controller: _streetController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(labelText: 'Street / Road'),
                  validator: (v) => Validators.validateRequired(v, 'Street'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('address_locality_field'),
                  controller: _localityController,
                  enabled: !_isSaving,
                  decoration:
                      const InputDecoration(labelText: 'Locality / Area'),
                  validator: (v) => Validators.validateRequired(v, 'Locality'),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const Key('address_city_field'),
                        controller: _cityController,
                        enabled: !_isSaving,
                        decoration: const InputDecoration(labelText: 'City'),
                        validator: (v) =>
                            Validators.validateRequired(v, 'City'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: TextFormField(
                        key: const Key('address_state_field'),
                        controller: _stateController,
                        enabled: !_isSaving,
                        decoration: const InputDecoration(labelText: 'State'),
                        validator: (v) =>
                            Validators.validateRequired(v, 'State'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('address_postal_field'),
                  controller: _postalCodeController,
                  enabled: !_isSaving,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(labelText: 'PIN Code'),
                  validator: Validators.validatePostalCode,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('address_instructions_field'),
                  controller: _instructionsController,
                  enabled: !_isSaving,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Delivery Instructions (Optional)',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isDefault,
                  onChanged: _isSaving || widget.isOnboarding
                      ? null
                      : (v) => setState(() => _isDefault = v ?? false),
                  title: const Text('Set as default delivery address'),
                ),
                const SizedBox(height: AppSpacing.md),
                if (_errorMessage != null) ...[
                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                ElevatedButton(
                  key: const Key('address_save_button'),
                  onPressed: _isSaving ? null : _saveAddress,
                  child: _isSaving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isEdit ? 'Save Changes' : 'Save Address'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
