/// Customer profile model backed by `public.profiles`.
class Profile {
  const Profile({
    required this.id,
    required this.role,
    this.fullName,
    this.phone,
    this.email,
    this.avatarUrl,
  });

  final String id;
  final String role;
  final String? fullName;
  final String? phone;
  final String? email;
  final String? avatarUrl;

  bool get hasCompletedName =>
      fullName != null && fullName!.trim().isNotEmpty;

  factory Profile.fromMap(Map<String, dynamic> map) {
    return Profile(
      id: map['id'] as String,
      role: (map['role'] as String?) ?? 'customer',
      fullName: map['full_name'] as String?,
      phone: map['phone'] as String?,
      email: map['email'] as String?,
      avatarUrl: map['avatar_url'] as String?,
    );
  }
}
