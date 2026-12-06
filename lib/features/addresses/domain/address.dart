/// Customer saved delivery address backed by `public.addresses`.
class Address {
  const Address({
    required this.id,
    required this.userId,
    required this.label,
    required this.recipientName,
    required this.phone,
    required this.houseDetails,
    required this.street,
    required this.locality,
    required this.city,
    required this.state,
    required this.postalCode,
    this.latitude,
    this.longitude,
    this.deliveryInstructions,
    this.isDefault = false,
  });

  final String id;
  final String userId;
  final String label;
  final String recipientName;
  final String phone;
  final String houseDetails;
  final String street;
  final String locality;
  final String city;
  final String state;
  final String postalCode;
  final double? latitude;
  final double? longitude;
  final String? deliveryInstructions;
  final bool isDefault;

  String get formattedSummary =>
      '$houseDetails, $street, $locality, $city, $state - $postalCode';

  factory Address.fromMap(Map<String, dynamic> map) {
    return Address(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      label: map['label'] as String,
      recipientName: map['recipient_name'] as String,
      phone: map['phone'] as String,
      houseDetails: map['house_details'] as String,
      street: map['street'] as String,
      locality: map['locality'] as String,
      city: map['city'] as String,
      state: map['state'] as String,
      postalCode: map['postal_code'] as String,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      deliveryInstructions: map['delivery_instructions'] as String?,
      isDefault: (map['is_default'] as bool?) ?? false,
    );
  }
}

/// Input payload for creating or updating an address.
class AddressDraft {
  const AddressDraft({
    required this.label,
    required this.recipientName,
    required this.phone,
    required this.houseDetails,
    required this.street,
    required this.locality,
    required this.city,
    required this.state,
    required this.postalCode,
    this.latitude,
    this.longitude,
    this.deliveryInstructions,
    this.isDefault = false,
  });

  final String label;
  final String recipientName;
  final String phone;
  final String houseDetails;
  final String street;
  final String locality;
  final String city;
  final String state;
  final String postalCode;
  final double? latitude;
  final double? longitude;
  final String? deliveryInstructions;
  final bool isDefault;

  Map<String, dynamic> toPayload({
    required String userId,
    required bool isDefaultValue,
  }) {
    return <String, dynamic>{
      'user_id': userId,
      'label': label,
      'recipient_name': recipientName.trim(),
      'phone': phone.trim(),
      'house_details': houseDetails.trim(),
      'street': street.trim(),
      'locality': locality.trim(),
      'city': city.trim(),
      'state': state.trim(),
      'postal_code': postalCode.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'delivery_instructions':
          (deliveryInstructions == null || deliveryInstructions!.trim().isEmpty)
              ? null
              : deliveryInstructions!.trim(),
      'is_default': isDefaultValue,
    };
  }
}
