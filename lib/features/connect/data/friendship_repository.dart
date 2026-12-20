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

    final escaped = trimmed.replaceAll(',', '');
    final rows = await SupabaseService.client
        .from('profiles')
        .select()
        .neq('id', _myId!)
        .or(
          'display_name.ilike.%$escaped%,'
          'email.ilike.%$escaped%,'
          'invite_code.ilike.%$escaped%',
        )
        .limit(15);

    return rows.map<UserProfile>(UserProfile.fromJson).toList();
  }

  /// Sends a pending friendship request to [targetUserId].
  Future<void> sendRequest(String targetUserId) async {
    if (!SupabaseService.isReady || _myId == null) return;
    await SupabaseService.client.from('friendships').insert({
      'requester_id': _myId,
      'addressee_id': targetUserId,
      'status': 'pending',
    });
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
        .eq('id', friendshipId);
  }

  /// Fetches accepted friends' profiles.
  Future<List<UserProfile>> getAcceptedFriends() async {
    if (!SupabaseService.isReady || _myId == null) return [];
    final myId = _myId!;

    final rows = await SupabaseService.client
        .from('friendships')
        .select(
          'requester_id, addressee_id, '
          'requester:profiles!friendships_requester_id_fkey(*), '
          'addressee:profiles!friendships_addressee_id_fkey(*)',
        )
        .eq('status', 'accepted')
        .or('requester_id.eq.$myId,addressee_id.eq.$myId');

    return rows.map<UserProfile>((row) {
      final isRequester = row['requester_id'] == myId;
      final partnerJson = (isRequester
          ? row['addressee']
          : row['requester']) as Map<String, dynamic>;
      return UserProfile.fromJson(partnerJson);
    }).toList();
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
        .eq('status', 'pending');

    return rows.map<FriendRequestItem>((row) {
      return FriendRequestItem(
        friendshipId: row['id'] as String,
        requester: UserProfile.fromJson(
          row['requester'] as Map<String, dynamic>,
        ),
      );
    }).toList();
  }
}
