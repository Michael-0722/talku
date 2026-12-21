import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/utils/permissions_helper.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/features/chat/data/presence_service.dart';
import 'package:talku/features/chat/domain/chat_friend.dart';
import 'package:talku/features/chat/presentation/chat_screen.dart';
import 'package:talku/features/connect/data/friendship_repository.dart';
import 'package:talku/features/connect/presentation/connect_screen.dart';
import 'package:talku/features/connect/presentation/qr_scanner_screen.dart';
import 'package:talku/features/profile/data/profile_repository.dart';
import 'package:talku/features/profile/presentation/profile_screen.dart';
import 'package:talku/services/supabase_service.dart';

/// Restrained, divider-free Messages inbox screen.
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
  String _userBio = 'Available';
  String _userInviteCode = 'TALKU-8492';
  String? _userAvatarUrl;
  bool _isActiveStatusOn = true;
  bool _unreadOnly = false;
  late List<ChatFriend> _friends;

  @override
  void initState() {
    super.initState();
    _friends = SupabaseService.isReady ? [] : _demoFriends;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(PermissionsHelper.requestInitialPermissions());
    });
    if (SupabaseService.isReady) {
      _loadFromSupabase();
      _presenceService.joinPresence(
        (ids) {
          if (!mounted) return;
          setState(() => _onlineIds = ids);
        },
        showActive: _isActiveStatusOn,
      );
      _subscribeInboxUpdates();
    }
  }

  void _subscribeInboxUpdates() {
    final myId = SupabaseService.client.auth.currentUser?.id;
    if (myId == null) return;

    _inboxChannel = SupabaseService.client
        .channel('inbox:$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final row = payload.newRecord.isNotEmpty
                ? payload.newRecord
                : payload.oldRecord;
            if (row['sender_id'] == myId || row['receiver_id'] == myId) {
              _loadFromSupabase();
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'calls',
          callback: (payload) {
            final row = payload.newRecord.isNotEmpty
                ? payload.newRecord
                : payload.oldRecord;
            if (row['caller_id'] == myId || row['callee_id'] == myId) {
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
        if (profile.inviteCode.isNotEmpty) {
          _userInviteCode = profile.inviteCode;
        }
        if (profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty) {
          _userAvatarUrl = profile.avatarUrl;
        }
      }
      final sorted = accepted.toList()
        ..sort((a, b) {
          final at = summaries[a.id]?.lastTimestamp ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final bt = summaries[b.id]?.lastTimestamp ??
              DateTime.fromMillisecondsSinceEpoch(0);
          return bt.compareTo(at);
        });
      _friends = sorted.map((u) {
        final summary = summaries[u.id];
        return ChatFriend(
          id: u.id,
          name: u.displayName,
          handle: '',
          avatarColor: TalkuColors.deepEmerald,
          isOnline: _onlineIds.contains(u.id),
          lastMessage: summary?.lastMessage ?? 'Start a conversation',
          lastTime: summary?.lastTime ?? '',
          unreadCount: summary?.unreadCount ?? 0,
        );
      }).toList();
    });
  }

  static const List<ChatFriend> _demoFriends = [
    ChatFriend(
      id: 'tsunayoshi',
      name: 'Tsunayoshi',
      handle: '',
      avatarColor: TalkuColors.deepEmerald,
      isOnline: true,
      lastMessage: 'Free for a quick call tonight?',
      lastTime: '9:38 PM',
      unreadCount: 1,
    ),
    ChatFriend(
      id: 'elisa',
      name: 'Elisa',
      handle: '',
      avatarColor: Color(0xFF0E4D37),
      isOnline: true,
      lastMessage: 'You: Sent the voice note',
      lastTime: '12:04 PM',
    ),
    ChatFriend(
      id: 'suresh',
      name: 'Suresh',
      handle: '',
      avatarColor: Color(0xFF1E5B4C),
      isOnline: false,
      lastMessage: 'Sounds good, catch up this weekend',
      lastTime: 'Yesterday',
    ),
    ChatFriend(
      id: 'jp',
      name: 'Jp',
      handle: '',
      avatarColor: Color(0xFF2B6F5E),
      isOnline: true,
      lastMessage: 'Audio call · 14m',
      lastTime: 'Thu',
    ),
    ChatFriend(
      id: 'damon',
      name: 'Damon',
      handle: '',
      avatarColor: Color(0xFF0D2621),
      isOnline: false,
      lastMessage: 'See you next week',
      lastTime: 'Tue',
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

  Future<void> _openScanQrSheet() async {
    final scannedCode = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => QrScannerScreen(
          myName: _userName,
          myInviteCode: _userInviteCode,
        ),
      ),
    );
    if (!mounted || scannedCode == null || scannedCode.trim().isEmpty) return;
    await _openConnectScreen(initialQuery: scannedCode.trim());
  }

  Future<void> _openConnectScreen({String? initialQuery}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConnectScreen(
          initialQuery: initialQuery,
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
          initialAvatarUrl: _userAvatarUrl,
          initialActiveStatus: _isActiveStatusOn,
          onSave: (name, bio) {
            setState(() {
              _userName = name;
              _userBio = bio;
            });
          },
          onAvatarChanged: (url) {
            setState(() => _userAvatarUrl = url);
          },
          onActiveStatusChanged: (enabled) {
            setState(() => _isActiveStatusOn = enabled);
            unawaited(_presenceService.setActiveStatus(enabled));
          },
          onSignOut: widget.onSignOut,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final query = _searchController.text.trim().toLowerCase();
    final storyFriends = _friends
        .where(
          (f) => query.isEmpty || f.name.toLowerCase().contains(query),
        )
        .toList();
    final chats = _filteredFriends;
    final noScrollbars =
        ScrollConfiguration.of(context).copyWith(scrollbars: false);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 54,
        titleSpacing: 18,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/icons/talku_icon.svg',
              width: 28,
              height: 28,
              semanticsLabel: 'Talku',
            ),
            const SizedBox(width: 9),
            Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                  color: scheme.onSurface,
                ),
                children: [
                  const TextSpan(text: 'Talk'),
                  TextSpan(
                    text: 'u',
                    style: TextStyle(
                      color: isDark
                          ? TalkuColors.signalMint
                          : TalkuColors.deepEmerald,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            offset: const Offset(0, 44),
            color: scheme.surface,
            elevation: 6,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: surface.border),
            ),
            onSelected: (value) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                if (value == 'scan') {
                  _openScanQrSheet();
                } else if (value == 'search') {
                  _openConnectScreen();
                }
              });
            },
            icon: Icon(
              Icons.add_rounded,
              size: 26,
              color: scheme.onSurface,
            ),
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'scan',
                height: 44,
                child: Row(
                  children: [
                    Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 19,
                      color: scheme.onSurface,
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'Scan QR',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'search',
                height: 44,
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 19,
                      color: scheme.onSurface,
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'Search',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 18),
            child: InkWell(
              onTap: _openProfilePage,
              borderRadius: BorderRadius.circular(18),
              child: TalkuAvatar(
                name: _userName,
                radius: 15,
                imageUrl: _userAvatarUrl,
              ),
            ),
          ),
        ],
      ),
      body: ScrollConfiguration(
        behavior: noScrollbars,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Compact rounded-rect Search bar
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
              child: SizedBox(
                height: 38,
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search',
                    hintStyle: TextStyle(
                      color: surface.mutedText,
                      fontSize: 14,
                    ),
                    fillColor: surface.subtleSurface,
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 38,
                    ),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 11, right: 7),
                      child: Icon(
                        Icons.search_rounded,
                        size: 17,
                        color: surface.mutedText,
                      ),
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 16),
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(vertical: 9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),

            // Horizontal Matte Friends Strip
            if (storyFriends.isNotEmpty)
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
                  itemCount: storyFriends.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final friend = storyFriends[index];
                    final isOnline = SupabaseService.isReady
                        ? _onlineIds.contains(friend.id)
                        : friend.isOnline;
                    return InkWell(
                      onTap: () => _openChat(friend),
                      borderRadius: BorderRadius.circular(12),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 52,
                          maxWidth: 74,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TalkuAvatar(
                              name: friend.name,
                              radius: 25,
                              isOnline: isOnline,
                              showOnlineDot: true,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              friend.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: surface.mutedText,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

            // Inverted-Ink Filter Chips (All / Unread)
            if (_friends.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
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

            // Divider-Free Conversation List
            Expanded(
              child: SafeArea(
                top: false,
                child: _friends.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'No conversations yet',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Add a friend by name, email, or invite code.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: surface.mutedText,
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextButton(
                                onPressed: _openConnectScreen,
                                style: TextButton.styleFrom(
                                  foregroundColor: surface.accentText,
                                ),
                                child: const Text(
                                  'Add a friend',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : chats.isEmpty
                        ? Center(
                            child: Text(
                              _unreadOnly ? 'No unread messages' : 'No results',
                              style: TextStyle(
                                fontSize: 14,
                                color: surface.mutedText,
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            color: scheme.primary,
                            backgroundColor: scheme.surface,
                            onRefresh: _loadFromSupabase,
                            child: ListView.builder(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              itemCount: chats.length,
                              itemBuilder: (context, index) {
                                final friend = chats[index];
                                final hasUnread = friend.unreadCount > 0;
                                final isOnline = SupabaseService.isReady
                                    ? _onlineIds.contains(friend.id)
                                    : friend.isOnline;

                                return InkWell(
                                  onTap: () => _openChat(friend),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        TalkuAvatar(
                                          name: friend.name,
                                          radius: 24,
                                          isOnline: isOnline,
                                          showOnlineDot: true,
                                        ),
                                        const SizedBox(width: 13),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.baseline,
                                                textBaseline:
                                                    TextBaseline.alphabetic,
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      friend.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        fontWeight: hasUnread
                                                            ? FontWeight.w700
                                                            : FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                  if (friend
                                                      .lastTime.isNotEmpty) ...[
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      friend.lastTime,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color:
                                                            surface.mutedText,
                                                        fontFeatures: const [
                                                          FontFeature
                                                              .tabularFigures(),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                friend.lastMessage,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: hasUnread
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                                  color: hasUnread
                                                      ? scheme.onSurface
                                                      : surface.mutedText,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (hasUnread) ...[
                                          const SizedBox(width: 12),
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? TalkuColors.signalMint
                                                  : TalkuColors.deepEmerald,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
              ),
            ),
          ],
        ),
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
    final scheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? scheme.onSurface : surface.subtleSurface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? scheme.surface : surface.mutedText,
          ),
        ),
      ),
    );
  }
}
