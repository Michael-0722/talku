import 'package:talku/core/utils/net_guard.dart';
import 'package:talku/features/profile/domain/user_profile.dart';
import 'package:talku/services/supabase_service.dart';

/// Represents an incoming pending friendship request.
class FriendRequestItem {
  const FriendRequestItem({
    required this.friendshipId,
    required this.requester,
  });

  final String friendshipId;
  final UserProfile requester;
}

/// Manages searching users and creating/accepting friendships in Supabase.
class FriendshipRepository {
  String? get _myId =>
      SupabaseService.isReady ? SupabaseService.client.auth.currentUser?.id : null;

  /// Searches `public.profiles` by display name, email, or invite code.
  Future<List<UserProfile>> searchUsers(String query) async {
    if (!SupabaseService.isReady || _myId == null) return [];
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];

    // Strip PostgREST filter syntax delimiters and SQL wildcard chars.
    final escaped = trimmed.replaceAll(RegExp(r'[,()%\*\\]'), '').trim();
    if (escaped.isEmpty) return [];
    final rows = await SupabaseService.client
        .from('profiles')
        .select()
        .neq('id', _myId!)
        .or(
          'display_name.ilike.%$escaped%,'
          'email.ilike.%$escaped%,'
          'invite_code.ilike.%$escaped%',
        )
        .limit(15)
        .timeout(NetGuard.readTimeout);

    return rows.map<UserProfile>(UserProfile.fromJson).toList();
  }

  /// Sends a pending friendship request to [targetUserId] if none already exists.
  Future<void> sendRequest(String targetUserId) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null || targetUserId == myId) {
      return;
    }

    final existing = await SupabaseService.client
        .from('friendships')
        .select('id, status')
        .or(
          'and(requester_id.eq.$myId,addressee_id.eq.$targetUserId),'
          'and(requester_id.eq.$targetUserId,addressee_id.eq.$myId)',
        )
        .limit(1)
        .timeout(NetGuard.readTimeout);

    if (existing.isNotEmpty) {
      throw StateError('Friendship or request already exists');
    }

    await SupabaseService.client.from('friendships').insert({
      'requester_id': myId,
      'addressee_id': targetUserId,
      'status': 'pending',
    }).timeout(NetGuard.writeTimeout);
  }

  /// Accepts or declines an incoming request.
  Future<void> respondToRequest({
    required String friendshipId,
    required bool accept,
  }) async {
    if (!SupabaseService.isReady) return;
    await SupabaseService.client
        .from('friendships')
        .update({'status': accept ? 'accepted' : 'declined'})
        .eq('id', friendshipId)
        .timeout(NetGuard.writeTimeout);
  }

  /// Fetches accepted friends' profiles (bounded to 200).
  Future<List<UserProfile>> getAcceptedFriends() async {
    if (!SupabaseService.isReady || _myId == null) return [];
    final myId = _myId!;

    final rows = await NetGuard.retryTransient(
      () => SupabaseService.client
          .from('friendships')
          .select(
            'requester_id, addressee_id, '
            'requester:profiles!friendships_requester_id_fkey(*), '
            'addressee:profiles!friendships_addressee_id_fkey(*)',
          )
          .eq('status', 'accepted')
          .or('requester_id.eq.$myId,addressee_id.eq.$myId')
          .limit(200),
      op: 'friends.list',
      maxAttempts: 2,
    );

    final profiles = <UserProfile>[];
    for (final row in rows) {
      final isRequester = row['requester_id'] == myId;
      final partnerJson = isRequester ? row['addressee'] : row['requester'];
      if (partnerJson is Map<String, dynamic>) {
        profiles.add(UserProfile.fromJson(partnerJson));
      }
    }
    return profiles;
  }

  /// Fetches pending incoming requests addressed to the current user.
  Future<List<FriendRequestItem>> getIncomingRequests() async {
    if (!SupabaseService.isReady || _myId == null) return [];
    final myId = _myId!;

    final rows = await SupabaseService.client
        .from('friendships')
        .select(
          'id, requester:profiles!friendships_requester_id_fkey(*)',
        )
        .eq('addressee_id', myId)
        .eq('status', 'pending')
        .limit(100)
        .timeout(NetGuard.readTimeout);

    final items = <FriendRequestItem>[];
    for (final row in rows) {
      final requesterJson = row['requester'];
      final id = row['id'] as String?;
      if (id != null && requesterJson is Map<String, dynamic>) {
        items.add(
          FriendRequestItem(
            friendshipId: id,
            requester: UserProfile.fromJson(requesterJson),
          ),
        );
      }
    }
    return items;
  }

  /// Lightweight count of pending incoming friend requests for live badge dots.
  Future<int> getIncomingRequestCount() async {
    if (!SupabaseService.isReady || _myId == null) return 0;
    final myId = _myId!;
    try {
      final rows = await SupabaseService.client
          .from('friendships')
          .select('id')
          .eq('addressee_id', myId)
          .eq('status', 'pending')
          .limit(100)
          .timeout(NetGuard.readTimeout);
      return rows.length;
    } catch (_) {
      return 0;
    }
  }
}
