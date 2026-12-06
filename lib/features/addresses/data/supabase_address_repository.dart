import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/address.dart';
import '../domain/address_repository.dart';

/// Supabase-backed implementation of [AddressRepository].
///
/// Respects `uq_addresses_default_per_user` via a two-step update with
/// prototype-level best-effort compensation (not an atomic transaction).
class SupabaseAddressRepository implements AddressRepository {
  SupabaseAddressRepository(this._client);

  final SupabaseClient _client;

  static const _selectColumns =
      'id, user_id, label, recipient_name, phone, house_details, street, '
      'locality, city, state, postal_code, latitude, longitude, '
      'delivery_instructions, is_default';

  String _requireUserId() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const AuthFailure('You must be signed in to manage addresses.');
    }
    return userId;
  }

  Future<String?> _findDefaultAddressId(String userId) async {
    final row = await _client
        .from('addresses')
        .select('id')
        .eq('user_id', userId)
        .eq('is_default', true)
        .maybeSingle();
    return row?['id'] as String?;
  }

  Future<void> _clearDefaultById({
    required String userId,
    required String addressId,
  }) async {
    await _client
        .from('addresses')
        .update(<String, dynamic>{'is_default': false})
        .eq('id', addressId)
        .eq('user_id', userId)
        .select('id')
        .single();
  }

  Future<Never> _compensateDefaultRestore({
    required String userId,
    required String? previousDefaultId,
    required Object originalError,
  }) async {
    final mappedOriginal = ErrorMapper.map(originalError);
    if (previousDefaultId == null) {
      throw mappedOriginal;
    }
    try {
      await _client
          .from('addresses')
          .update(<String, dynamic>{'is_default': true})
          .eq('id', previousDefaultId)
          .eq('user_id', userId)
          .select('id')
          .single();
    } catch (restoreError) {
      final mappedRestore = ErrorMapper.map(restoreError);
      throw UnexpectedFailure(
        '${mappedOriginal.message} Additionally, restoring your previous '
        'default address failed: ${mappedRestore.message}',
      );
    }
    throw mappedOriginal;
  }

  @override
  Future<List<Address>> fetchAddresses() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const [];

    try {
      final rows = await _client
          .from('addresses')
          .select(_selectColumns)
          .eq('user_id', userId)
          .order('is_default', ascending: false)
          .order('created_at', ascending: false);

      return rows.map(Address.fromMap).toList();
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<Address> addAddress(AddressDraft draft) async {
    final userId = _requireUserId();
    final existing = await fetchAddresses();
    final makeDefault = existing.isEmpty || draft.isDefault;
    final previousDefaultId = makeDefault
        ? existing.where((a) => a.isDefault).firstOrNull?.id
        : null;

    try {
      if (previousDefaultId != null) {
        await _clearDefaultById(userId: userId, addressId: previousDefaultId);
      }

      final inserted = await _client
          .from('addresses')
          .insert(
            draft.toPayload(userId: userId, isDefaultValue: makeDefault),
          )
          .select(_selectColumns)
          .single();

      return Address.fromMap(inserted);
    } catch (error) {
      await _compensateDefaultRestore(
        userId: userId,
        previousDefaultId: previousDefaultId,
        originalError: error,
      );
    }
  }

  @override
  Future<Address> updateAddress({
    required String addressId,
    required AddressDraft draft,
  }) async {
    final userId = _requireUserId();
    String? previousDefaultId;
    if (draft.isDefault) {
      try {
        final currentDefault = await _findDefaultAddressId(userId);
        if (currentDefault != null && currentDefault != addressId) {
          previousDefaultId = currentDefault;
        }
      } catch (error) {
        throw ErrorMapper.map(error);
      }
    }

    final payload = draft.toPayload(
      userId: userId,
      isDefaultValue: draft.isDefault,
    )..remove('user_id'); // Keep ownership immutable on update

    try {
      if (previousDefaultId != null) {
        await _clearDefaultById(
          userId: userId,
          addressId: previousDefaultId,
        );
      }

      final updated = await _client
          .from('addresses')
          .update(payload)
          .eq('id', addressId)
          .eq('user_id', userId)
          .select(_selectColumns)
          .single();

      return Address.fromMap(updated);
    } catch (error) {
      await _compensateDefaultRestore(
        userId: userId,
        previousDefaultId: previousDefaultId,
        originalError: error,
      );
    }
  }

  @override
  Future<void> deleteAddress(String addressId) async {
    final userId = _requireUserId();
    try {
      await _client
          .from('addresses')
          .delete()
          .eq('id', addressId)
          .eq('user_id', userId);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<void> setDefaultAddress(String addressId) async {
    final userId = _requireUserId();
    final String? previousDefaultId;
    try {
      previousDefaultId = await _findDefaultAddressId(userId);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
    if (previousDefaultId == addressId) return;

    try {
      if (previousDefaultId != null) {
        await _clearDefaultById(userId: userId, addressId: previousDefaultId);
      }

      await _client
          .from('addresses')
          .update(<String, dynamic>{'is_default': true})
          .eq('id', addressId)
          .eq('user_id', userId)
          .select(_selectColumns)
          .single();
    } catch (error) {
      await _compensateDefaultRestore(
        userId: userId,
        previousDefaultId: previousDefaultId,
        originalError: error,
      );
    }
  }
}
