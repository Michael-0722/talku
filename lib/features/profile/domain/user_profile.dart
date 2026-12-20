/// Model representing a row in Supabase `public.profiles`.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    required this.email,
    required this.bio,
    required this.inviteCode,
    this.avatarUrl,
  });

  final String id;
  final String displayName;
  final String email;
  final String bio;
  final String inviteCode;
  final String? avatarUrl;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      displayName: (json['display_name'] as String?) ?? 'User',
      email: (json['email'] as String?) ?? '',
      bio: (json['bio'] as String?) ?? 'Available for calls',
      inviteCode: (json['invite_code'] as String?) ?? '',
      avatarUrl: json['avatar_url'] as String?,
    );
  }
}
