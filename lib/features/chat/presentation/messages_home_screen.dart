import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/features/chat/data/presence_service.dart';
import 'package:talku/features/chat/domain/chat_friend.dart';
import 'package:talku/features/chat/presentation/chat_screen.dart';
import 'package:talku/features/connect/data/friendship_repository.dart';
import 'package:talku/features/connect/presentation/connect_screen.dart';
import 'package:talku/features/profile/data/profile_repository.dart';
import 'package:talku/features/profile/presentation/profile_screen.dart';
import 'package:talku/services/supabase_service.dart';

/// Home inbox screen with Search, horizontal Friends strip, All/Unread filters,
/// and 1-on-1 chat threads.
class MessagesHomeScreen extends StatefulWidget {
  const MessagesHomeScreen({
    super.key,
    required this.currentUserName,
    required this.onSignOut,
  });

  final String currentUserName;
  final VoidCallback onSignOut;

  @override
  State<MessagesHomeScreen> createState() => _MessagesHomeScreenState();
}

class _MessagesHomeScreenState extends State<MessagesHomeScreen> {
  final _searchController = TextEditingController();
  final _friendshipRepo = FriendshipRepository();
  final _chatRepo = ChatRepository();
  final _profileRepo = ProfileRepository();
  final _presenceService = PresenceService();
  RealtimeChannel? _inboxChannel;
  Set<String> _onlineIds = {};
  late String _userName = widget.currentUserName;
  String _userBio = 'Available for calls';
  bool _unreadOnly = false;
  late List<ChatFriend> _friends;

  @override
  void initState() {
    super.initState();
    _friends = SupabaseService.isReady ? [] : _demoFriends;
    if (SupabaseService.isReady) {
      _loadFromSupabase();
      _presenceService.joinPresence((ids) {
        if (!mounted) return;
        setState(() => _onlineIds = ids);
      });
      _subscribeInboxUpdates();
    }
  }

  void _subscribeInboxUpdates() {
    final myId = SupabaseService.client.auth.currentUser?.id;
    if (myId == null) return;

    _inboxChannel = SupabaseService.client
        .channel('inbox:$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final row = payload.newRecord;
            if (row['sender_id'] == myId || row['receiver_id'] == myId) {
              _loadFromSupabase();
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'friendships',
          callback: (payload) {
            final record = payload.newRecord.isNotEmpty
                ? payload.newRecord
                : payload.oldRecord;
            if (record['requester_id'] == myId ||
                record['addressee_id'] == myId) {
              _loadFromSupabase();
            }
          },
        )
        .subscribe();
  }

  Future<void> _loadFromSupabase() async {
    final profile = await _profileRepo.getMyProfile();
    final accepted = await _friendshipRepo.getAcceptedFriends();
    final summaries = await _chatRepo.fetchConversationSummaries();
    if (!mounted) return;
    setState(() {
      if (profile != null) {
        _userName = profile.displayName;
        _userBio = profile.bio;
      }
      _friends = accepted.map((u) {
        final summary = summaries[u.id];
        return ChatFriend(
          id: u.id,
          name: u.displayName,
          handle: '',
          avatarColor: TalkuColors.signalMint,
          isOnline: _onlineIds.contains(u.id),
          lastMessage: summary?.lastMessage ?? 'Tap to start chatting',
          lastTime: summary?.lastTime ?? 'Connected',
          unreadCount: summary?.unreadCount ?? 0,
        );
      }).toList();
    });
  }

  static const List<ChatFriend> _demoFriends = [
    const ChatFriend(
      id: 'alex',
      name: 'Alex',
      handle: '@alex',
      avatarColor: TalkuColors.signalMint,
      isOnline: true,
      lastMessage: '2 new messages',
      lastTime: 'Just now',
      unreadCount: 2,
    ),
    const ChatFriend(
      id: 'elisa',
      name: 'Elisa',
      handle: '@elisa',
      avatarColor: Color(0xFF0E4D37),
      isOnline: true,
      lastMessage: 'You: See you tonight!',
      lastTime: '12:00 pm',
    ),
    const ChatFriend(
      id: 'suresh',
      name: 'Suresh',
      handle: '@suresh',
      avatarColor: Color(0xFF1E5B4C),
      isOnline: false,
      lastMessage: 'Reacted to your message',
      lastTime: 'Yesterday',
      unreadCount: 1,
    ),
    const ChatFriend(
      id: 'jp',
      name: 'Jp',
      handle: '@jp',
      avatarColor: Color(0xFF2B6F5E),
      isOnline: true,
      lastMessage: 'Morningggg',
      lastTime: '2d',
    ),
    const ChatFriend(
      id: 'damon',
      name: 'Damon',
      handle: '@damon',
      avatarColor: Color(0xFF0D2621),
      isOnline: false,
      lastMessage: 'The call has been ended',
      lastTime: '3d',
    ),
  ];

  @override
  void dispose() {
    _inboxChannel?.unsubscribe();
    _presenceService.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<ChatFriend> get _filteredFriends {
    final query = _searchController.text.trim().toLowerCase();
    return _friends.where((f) {
      final matchesQuery =
          query.isEmpty || f.name.toLowerCase().contains(query);
      final matchesFilter = !_unreadOnly || f.unreadCount > 0;
      return matchesQuery && matchesFilter;
    }).toList();
  }

  Future<void> _openChat(ChatFriend friend) async {
    final index = _friends.indexWhere((f) => f.id == friend.id);
    if (index != -1 && _friends[index].unreadCount > 0) {
      setState(() {
        _friends[index] = _friends[index].copyWith(unreadCount: 0);
      });
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          partnerId: SupabaseService.isReady ? friend.id : null,
          partnerName: friend.name,
          isPartnerOnline: SupabaseService.isReady
              ? _onlineIds.contains(friend.id)
              : friend.isOnline,
        ),
      ),
    );
    if (SupabaseService.isReady) {
      await _loadFromSupabase();
    }
  }

  Future<void> _openConnectScreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConnectScreen(
          onFriendAdded: (friend) {
            if (_friends.any((f) => f.id == friend.id)) return;
            setState(() => _friends.insert(0, friend));
          },
        ),
      ),
    );
    if (SupabaseService.isReady) {
      await _loadFromSupabase();
    }
  }

  void _openProfilePage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          initialName: _userName,
          initialBio: _userBio,
          onSave: (name, bio) {
            setState(() {
              _userName = name;
              _userBio = bio;
            });
          },
          onSignOut: widget.onSignOut,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final query = _searchController.text.trim().toLowerCase();
    final storyFriends = _friends
        .where(
          (f) => query.isEmpty || f.name.toLowerCase().contains(query),
        )
        .toList();
    final chats = _filteredFriends;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 18,
        title: const Text(
          'Messages',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Add Friend',
            onPressed: _openConnectScreen,
            icon: const Icon(Icons.person_add_alt_1_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: InkWell(
              onTap: _openProfilePage,
              borderRadius: BorderRadius.circular(20),
              child: CircleAvatar(
                radius: 18,
                backgroundColor: TalkuColors.signalMint,
                child: Text(
                  _userName.isNotEmpty ? _userName[0].toUpperCase() : 'Y',
                  style: const TextStyle(
                    color: TalkuColors.darkCanvas,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search friends or chats...',
                prefixIcon: Icon(Icons.search_rounded, color: surface.mutedText),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: surface.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: surface.border),
                ),
              ),
            ),
          ),

          // Horizontal Friends / Followed Users Strip
          if (storyFriends.isNotEmpty)
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: storyFriends.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final friend = storyFriends[index];
                  final isOnline = SupabaseService.isReady
                      ? _onlineIds.contains(friend.id)
                      : friend.isOnline;
                  return InkWell(
                    onTap: () => _openChat(friend),
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 60,
                      child: Column(
                        children: [
                          Stack(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(2.5),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isOnline
                                        ? TalkuColors.signalMint
                                        : surface.border,
                                    width: 2,
                                  ),
                                ),
                                child: CircleAvatar(
                                  radius: 25,
                                  backgroundColor: friend.avatarColor,
                                  child: Text(
                                    friend.name[0],
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                              ),
                              if (isOnline)
                                Positioned(
                                  right: 2,
                                  bottom: 2,
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: TalkuColors.signalMint,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Theme.of(
                                          context,
                                        ).scaffoldBackgroundColor,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            friend.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

          // All / Unread Filter Pills
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                _FilterChip(
                  label: 'All',
                  selected: !_unreadOnly,
                  onTap: () => setState(() => _unreadOnly = false),
                ),
                const SizedBox(width: 8),
                _FilterChip(
                  label: 'Unread',
                  selected: _unreadOnly,
                  onTap: () => setState(() => _unreadOnly = true),
                ),
              ],
            ),
          ),

          // Chat Threads List
          Expanded(
            child: SafeArea(
              top: false,
              child: chats.isEmpty
                  ? Center(
                      child: Text(
                        'No matching chats',
                        style: TextStyle(color: surface.mutedText),
                      ),
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: chats.length,
                    separatorBuilder: (_, _) => Divider(
                      indent: 76,
                      endIndent: 16,
                      color: surface.border,
                    ),
                    itemBuilder: (context, index) {
                      final friend = chats[index];
                      final hasUnread = friend.unreadCount > 0;
                      final isOnline = SupabaseService.isReady
                          ? _onlineIds.contains(friend.id)
                          : friend.isOnline;

                      return ListTile(
                        onTap: () => _openChat(friend),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: Stack(
                          children: [
                            CircleAvatar(
                              radius: 25,
                              backgroundColor: friend.avatarColor,
                              child: Text(
                                friend.name[0],
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                            if (isOnline)
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: TalkuColors.signalMint,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Theme.of(
                                        context,
                                      ).scaffoldBackgroundColor,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        title: Text(
                          friend.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: hasUnread
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          friend.lastMessage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: hasUnread
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: hasUnread
                                ? surface.accentText
                                : surface.mutedText,
                          ),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              friend.lastTime,
                              style: TextStyle(
                                fontSize: 12,
                                color: hasUnread
                                    ? surface.accentText
                                    : surface.mutedText,
                              ),
                            ),
                            if (hasUnread) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: TalkuColors.signalMint,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${friend.unreadCount}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: TalkuColors.darkCanvas,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? TalkuColors.signalMint
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? TalkuColors.signalMint : surface.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? TalkuColors.darkCanvas : surface.mutedText,
          ),
        ),
      ),
    );
  }
}
