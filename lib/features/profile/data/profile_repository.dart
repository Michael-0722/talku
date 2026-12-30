import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/utils/net_guard.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/features/profile/domain/user_profile.dart';
import 'package:talku/services/supabase_service.dart';

/// Reads and updates the current user's row in `public.profiles`.
class ProfileRepository {
  static const int _signedAvatarTtlSeconds = 3600 * 24;

  Future<UserProfile?> getMyProfile() async {
    if (!SupabaseService.isReady) return null;
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return null;

    final data = await SupabaseService.client
        .from('profiles')
        .select()
        .eq('id', userId)
        .maybeSingle()
        .timeout(NetGuard.readTimeout);

    if (data == null) return null;
    final profile = UserProfile.fromJson(data);
    final resolvedAvatar = await resolveAvatarUrl(profile.avatarUrl);
    if (resolvedAvatar != null && resolvedAvatar != profile.avatarUrl) {
      return UserProfile(
        id: profile.id,
        displayName: profile.displayName,
        email: profile.email,
        bio: profile.bio,
        inviteCode: profile.inviteCode,
        avatarUrl: resolvedAvatar,
      );
    }
    return profile;
  }

  /// Resolves a stored avatar storage path to a signed URL (passes HTTP URLs through).
  Future<String?> resolveAvatarUrl(String? raw) async {
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    if (!SupabaseService.isReady) return null;
    try {
      return await SupabaseService.client.storage
          .from(ChatRepository.mediaBucket)
          .createSignedUrl(raw, _signedAvatarTtlSeconds)
          .timeout(NetGuard.readTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<void> updateProfile({
    required String displayName,
    required String bio,
  }) async {
    if (!SupabaseService.isReady) return;
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return;

    await SupabaseService.client
        .from('profiles')
        .update({
          'display_name': displayName,
          'bio': bio,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', userId)
        .timeout(NetGuard.writeTimeout);
  }

  /// Uploads a profile picture to a unique path under `chat-media/$userId/`
  /// (`upsert: false` so it works with INSERT-only Storage RLS policies and
  /// avoids stale browser/image caching), persists its storage path to
  /// `profiles.avatar_url`, and returns a fresh signed URL.
  Future<String?> uploadAvatar({
    required Uint8List bytes,
    String extension = 'png',
    String contentType = 'image/png',
  }) async {
    if (!SupabaseService.isReady) return null;
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return null;

    final cleanExt = extension.replaceAll(RegExp(r'[^a-z0-9]'), '');
    final ext = cleanExt.isEmpty ? 'png' : cleanExt;
    final storagePath =
        '$userId/avatar_${DateTime.now().millisecondsSinceEpoch}.$ext';

    await SupabaseService.client.storage
        .from(ChatRepository.mediaBucket)
        .uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: false),
        )
        .timeout(NetGuard.uploadTimeout);

    await SupabaseService.client
        .from('profiles')
        .update({
          'avatar_url': storagePath,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', userId)
        .timeout(NetGuard.writeTimeout);

    final signedUrl = await resolveAvatarUrl(storagePath);
    if (signedUrl == null || signedUrl.isEmpty) {
      throw StateError('Avatar uploaded, but could not generate preview URL.');
    }
    return signedUrl;
  }
}
