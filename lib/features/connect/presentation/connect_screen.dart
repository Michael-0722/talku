import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/features/chat/domain/chat_friend.dart';
import 'package:talku/features/connect/data/friendship_repository.dart';
import 'package:talku/features/profile/data/profile_repository.dart';
import 'package:talku/features/profile/domain/user_profile.dart';
import 'package:talku/services/supabase_service.dart';

/// Screen to search by Name, Email, or Invite Code, share your own code,
/// and accept/decline incoming friend requests.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.onFriendAdded,
  });

  final void Function(ChatFriend friend) onFriendAdded;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _searchController = TextEditingController();
  final _friendshipRepo = FriendshipRepository();
  final _profileRepo = ProfileRepository();

  String _myInviteCode = 'TALKU-8492';
  List<UserProfile> _searchResults = [];
  List<FriendRequestItem> _incomingRequests = [];
  final Set<String> _sentIds = {};
  bool _isSearching = false;
  bool _loadingRequests = false;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.isReady) {
      _loadInitial();
    } else {
      _searchController.text = 'Maya';
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() => _loadingRequests = true);
    try {
      final profile = await _profileRepo.getMyProfile();
      final requests = await _friendshipRepo.getIncomingRequests();
      if (!mounted) return;
      setState(() {
        if (profile != null && profile.inviteCode.isNotEmpty) {
          _myInviteCode = profile.inviteCode;
        }
        _incomingRequests = requests;
      });
    } finally {
      if (mounted) setState(() => _loadingRequests = false);
    }
  }

  Future<void> _runSearch(String query) async {
    if (!SupabaseService.isReady) {
      setState(() {});
      return;
    }
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    setState(() => _isSearching = true);
    try {
      final results = await _friendshipRepo.searchUsers(query);
      if (mounted) setState(() => _searchResults = results);
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  Future<void> _sendRequestToProfile(UserProfile target) async {
    setState(() => _sentIds.add(target.id));
    try {
      await _friendshipRepo.sendRequest(target.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Connection request sent to ${target.displayName}!')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _sentIds.remove(target.id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Already connected or request pending.')),
      );
    }
  }

  Future<void> _respond(FriendRequestItem item, bool accept) async {
    await _friendshipRepo.respondToRequest(
      friendshipId: item.friendshipId,
      accept: accept,
    );
    if (!mounted) return;
    setState(() => _incomingRequests.removeWhere((r) => r.friendshipId == item.friendshipId));
    if (accept) {
      widget.onFriendAdded(
        ChatFriend(
          id: item.requester.id,
          name: item.requester.displayName,
          handle: '',
          avatarColor: const Color(0xFF1E5B4C),
          isOnline: true,
          lastMessage: 'You are now connected!',
          lastTime: 'Now',
          unreadCount: 1,
        ),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Add Friend')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'SEARCH BY NAME, EMAIL, OR CODE',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
              color: surface.mutedText,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _searchController,
            onChanged: _runSearch,
            decoration: InputDecoration(
              hintText: 'Name, email, or TALKU-4821',
              prefixIcon: Icon(Icons.search_rounded, color: surface.mutedText),
              suffixIcon: _isSearching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          if (SupabaseService.isReady) ...[
            for (final user in _searchResults)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: surface.border),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: const Color(0xFF0E4D37),
                      child: Text(
                        user.displayName[0].toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.displayName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Code: ${user.inviteCode}',
                            style: TextStyle(
                              fontSize: 12,
                              color: surface.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: _sentIds.contains(user.id)
                          ? null
                          : () => _sendRequestToProfile(user),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(88, 40),
                      ),
                      child: Text(
                        _sentIds.contains(user.id) ? 'Sent' : 'Connect',
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: surface.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your Invite Code',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _myInviteCode,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: TalkuColors.signalMint,
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _myInviteCode));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Invite code copied!')),
                        );
                      },
                      child: const Text('Copy'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_loadingRequests)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_incomingRequests.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'INCOMING REQUESTS',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: surface.mutedText,
              ),
            ),
            const SizedBox(height: 8),
            for (final req in _incomingRequests)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: surface.border),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: const Color(0xFF1E5B4C),
                          child: Text(
                            req.requester.displayName[0].toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                req.requester.displayName,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Wants to connect with you',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: surface.mutedText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () => _respond(req, true),
                            child: const Text('Accept'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _respond(req, false),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text('Decline'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
