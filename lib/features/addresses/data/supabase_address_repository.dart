import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/address.dart';
import '../domain/address_repository.dart';

/// Supabase-backed implementation of [AddressRepository].
///
/// Respects the partial unique index `uq_addresses_default_per_user` by
/// clearing existing defaults before setting a new default address.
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

  Future<void> _clearDefaults(String userId) async {
    await _client
        .from('addresses')
        .update(<String, dynamic>{'is_default': false})
        .eq('user_id', userId)
        .eq('is_default', true);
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
    try {
      final existing = await fetchAddresses();
      final makeDefault = existing.isEmpty || draft.isDefault;
      if (makeDefault && existing.any((a) => a.isDefault)) {
        await _clearDefaults(userId);
      }

      final inserted = await _client
          .from('addresses')
          .insert(draft.toPayload(userId: userId, isDefaultValue: makeDefault))
          .select(_selectColumns)
          .single();

      return Address.fromMap(inserted);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<Address> updateAddress({
    required String addressId,
    required AddressDraft draft,
  }) async {
    final userId = _requireUserId();
    try {
      if (draft.isDefault) {
        await _clearDefaults(userId);
      }

      final payload = draft.toPayload(
        userId: userId,
        isDefaultValue: draft.isDefault,
      )..remove('user_id'); // Keep ownership immutable on update

      final updated = await _client
          .from('addresses')
          .update(payload)
          .eq('id', addressId)
          .eq('user_id', userId)
          .select(_selectColumns)
          .single();

      return Address.fromMap(updated);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<void> deleteAddress(String addressId) async {
    final userId = _requireUserId();
    try {
      final existing = await fetchAddresses();
      final target = existing.where((a) => a.id == addressId).firstOrNull;

      await _client
          .from('addresses')
          .delete()
          .eq('id', addressId)
          .eq('user_id', userId);

      if (target != null && target.isDefault) {
        final remaining = existing.where((a) => a.id != addressId).toList();
        if (remaining.isNotEmpty) {
          await setDefaultAddress(remaining.first.id);
        }
      }
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  @override
  Future<void> setDefaultAddress(String addressId) async {
    final userId = _requireUserId();
    try {
      await _clearDefaults(userId);
      await _client
          .from('addresses')
          .update(<String, dynamic>{'is_default': true})
          .eq('id', addressId)
          .eq('user_id', userId);
    } catch (error) {
      throw ErrorMapper.map(error);
    }
  }
}
