import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/utils/net_guard.dart';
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

enum _DesktopTab { chats, connect, profile }

class _MessagesHomeScreenState extends State<MessagesHomeScreen>
    with WidgetsBindingObserver {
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
  _DesktopTab _desktopTab = _DesktopTab.chats;
  ChatFriend? _selectedFriend;
  bool _isRefreshingInbox = false;
  bool _pendingInboxRefresh = false;
  int _pendingRequestCount = 0;
  String? _inboxError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (SupabaseService.isReady) {
      // Stale-while-revalidate: show cached inbox immediately on first frame.
      _friends = ChatRepository.getCachedInbox() ?? [];
    } else {
      _friends = List<ChatFriend>.from(_demoFriends);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(PermissionsHelper.requestInitialPermissions());
    });
    if (SupabaseService.isReady) {
      unawaited(_loadFromSupabase());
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && SupabaseService.isReady) {
      unawaited(_loadFromSupabase());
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
    // Coalesce bursty realtime events so only one inbox fetch runs at a time.
    if (_isRefreshingInbox) {
      _pendingInboxRefresh = true;
      return;
    }
    _isRefreshingInbox = true;
    try {
      final results = await Future.wait<dynamic>([
        _profileRepo.getMyProfile().then<dynamic>(
          (v) => v,
          onError: (_) => null,
        ),
        _friendshipRepo.getAcceptedFriends(),
        _chatRepo.fetchConversationSummaries(),
        _friendshipRepo.getIncomingRequestCount(),
      ]);
      final profile = results[0];
      final accepted = results[1] as List;
      final summaries = results[2] as Map<String, ConversationSummary>;
      final pendingCount = results[3] as int;
      if (!mounted) return;
      setState(() {
        _inboxError = null;
        _pendingRequestCount = pendingCount;
        if (profile != null) {
          _userName = profile.displayName as String;
          _userBio = profile.bio as String;
          if ((profile.inviteCode as String).isNotEmpty) {
            _userInviteCode = profile.inviteCode as String;
          }
          final avatarUrl = profile.avatarUrl as String?;
          if (avatarUrl != null && avatarUrl.isNotEmpty) {
            _userAvatarUrl = avatarUrl;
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
            id: u.id as String,
            name: u.displayName as String,
            handle: '',
            avatarColor: TalkuColors.deepEmerald,
            isOnline: _onlineIds.contains(u.id),
            lastMessage: summary?.lastMessage ?? 'Start a conversation',
            lastTime: summary?.lastTime ?? '',
            unreadCount: summary?.unreadCount ?? 0,
          );
        }).toList();
        ChatRepository.setCachedInbox(_friends);
        if (_selectedFriend != null) {
          final updatedIdx =
              _friends.indexWhere((f) => f.id == _selectedFriend!.id);
          _selectedFriend = updatedIdx != -1 ? _friends[updatedIdx] : null;
        }
      });
    } catch (e) {
      NetGuard.logOp('inbox.load', state: 'failed', error: e);
      if (mounted) {
        setState(
          () => _inboxError = 'Offline or slow connection. Pull to retry.',
        );
      }
    } finally {
      _isRefreshingInbox = false;
      if (_pendingInboxRefresh && mounted) {
        _pendingInboxRefresh = false;
        unawaited(_loadFromSupabase());
      }
    }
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
      lastMessage: 'Audio call Â· 14m',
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
    WidgetsBinding.instance.removeObserver(this);
    unawaited(SupabaseService.removeChannel(_inboxChannel));
    _inboxChannel = null;
    unawaited(_presenceService.dispose());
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

  int get _totalUnreadCount =>
      _friends.fold<int>(0, (sum, f) => sum + f.unreadCount);

  Future<void> _openChat(ChatFriend friend) async {
    final index = _friends.indexWhere((f) => f.id == friend.id);
    if (index != -1 && _friends[index].unreadCount > 0) {
      setState(() {
        _friends[index] = _friends[index].copyWith(unreadCount: 0);
      });
    }
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;
    if (isDesktop) {
      setState(() {
        _desktopTab = _DesktopTab.chats;
        _selectedFriend = index != -1 ? _friends[index] : friend;
      });
      return;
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
    if (MediaQuery.sizeOf(context).width >= 900 && initialQuery == null) {
      setState(() => _desktopTab = _DesktopTab.connect);
      return;
    }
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
    if (MediaQuery.sizeOf(context).width >= 900) {
      setState(() => _desktopTab = _DesktopTab.profile);
      return;
    }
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
    if (MediaQuery.sizeOf(context).width >= 900) {
      return _buildDesktopShell(context, surface, scheme, isDark);
    }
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
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  Icons.add_rounded,
                  size: 26,
                  color: scheme.onSurface,
                ),
                if (_pendingRequestCount > 0)
                  Positioned(
                    right: -4,
                    top: -3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4.5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: TalkuColors.coralRed,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _pendingRequestCount > 99
                            ? '99+'
                            : '$_pendingRequestCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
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
                    Text(
                      _pendingRequestCount > 0
                          ? 'Requests & Search ($_pendingRequestCount)'
                          : 'Search',
                      style: const TextStyle(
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

            // Offline / sync warning strip
            if (_inboxError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _inboxError!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: TalkuColors.warmAmber,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _loadFromSupabase,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Retry'),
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

  Widget _buildDesktopShell(
    BuildContext context,
    TalkuSurfaceTheme surface,
    ColorScheme scheme,
    bool isDark,
  ) {
    final chats = _filteredFriends;
    final unreadTotal = _totalUnreadCount;
    final accent = isDark ? TalkuColors.signalMint : TalkuColors.deepEmerald;

    return Scaffold(
      body: Row(
        children: [
          // 1. Far-left icon rail (SeaTalk-style)
          Container(
            width: 64,
            decoration: BoxDecoration(
              color: surface.subtleSurface,
              border: Border(
                right: BorderSide(color: surface.border, width: 1),
              ),
            ),
            child: Column(
              children: [
                const SizedBox(height: 16),
                InkWell(
                  onTap: () => setState(() => _desktopTab = _DesktopTab.profile),
                  borderRadius: BorderRadius.circular(22),
                  child: Tooltip(
                    message: _userName,
                    child: TalkuAvatar(
                      name: _userName,
                      radius: 18,
                      imageUrl: _userAvatarUrl,
                      isOnline: _isActiveStatusOn,
                      showOnlineDot: true,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _DesktopRailButton(
                  icon: Icons.chat_bubble_rounded,
                  tooltip: 'Chats',
                  selected: _desktopTab == _DesktopTab.chats,
                  accent: accent,
                  muted: surface.mutedText,
                  badgeCount: unreadTotal,
                  onTap: () => setState(() => _desktopTab = _DesktopTab.chats),
                ),
                const SizedBox(height: 8),
                _DesktopRailButton(
                  icon: Icons.person_add_alt_1_rounded,
                  tooltip: _pendingRequestCount > 0
                      ? 'Connect ($_pendingRequestCount pending)'
                      : 'Connect / Add friend',
                  selected: _desktopTab == _DesktopTab.connect,
                  accent: accent,
                  muted: surface.mutedText,
                  badgeCount: _pendingRequestCount,
                  onTap: () => setState(() => _desktopTab = _DesktopTab.connect),
                ),
                const Spacer(),
                _DesktopRailButton(
                  icon: Icons.settings_outlined,
                  tooltip: 'Settings & Profile',
                  selected: _desktopTab == _DesktopTab.profile,
                  accent: accent,
                  muted: surface.mutedText,
                  onTap: () => setState(() => _desktopTab = _DesktopTab.profile),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),

          // 2. Middle conversation sidebar
          Container(
            width: 320,
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(
                right: BorderSide(color: surface.border, width: 1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Crisp desktop sidebar header
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 10, 6),
                  child: Row(
                    children: [
                      Text(
                        'Chats',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.35,
                          color: scheme.onSurface,
                        ),
                      ),
                      const Spacer(),
                      Tooltip(
                        message: 'New connection',
                        child: SizedBox(
                          width: 32,
                          height: 32,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            onPressed: () => setState(
                              () => _desktopTab = _DesktopTab.connect,
                            ),
                            icon: Icon(
                              Icons.edit_square,
                              size: 18,
                              color: surface.mutedText,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Search input
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  child: SizedBox(
                    height: 34,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 13.5),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Search chats',
                        hintStyle: TextStyle(
                          color: surface.mutedText,
                          fontSize: 13.5,
                        ),
                        filled: true,
                        fillColor: surface.subtleSurface,
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 16,
                          color: surface.mutedText,
                        ),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                padding: EdgeInsets.zero,
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {});
                                },
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 15,
                                ),
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(vertical: 7),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: surface.border,
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Filter strip (All / Unread)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(
                    children: [
                      _FilterChip(
                        label: 'All',
                        selected: !_unreadOnly,
                        onTap: () => setState(() => _unreadOnly = false),
                      ),
                      const SizedBox(width: 6),
                      _FilterChip(
                        label: unreadTotal > 0
                            ? 'Unread ($unreadTotal)'
                            : 'Unread',
                        selected: _unreadOnly,
                        onTap: () => setState(() => _unreadOnly = true),
                      ),
                    ],
                  ),
                ),

                // Conversations list
                Expanded(
                  child: _friends.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'No conversations yet',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Add a friend to start chatting.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: surface.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : chats.isEmpty
                          ? Center(
                              child: Text(
                                _unreadOnly
                                    ? 'No unread messages'
                                    : 'No results',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: surface.mutedText,
                                ),
                              ),
                            )
                          : ListView.builder(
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
                                final isSelected =
                                    _desktopTab == _DesktopTab.chats &&
                                        _selectedFriend?.id == friend.id;

                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Material(
                                    color: isSelected
                                        ? surface.subtleSurface
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    child: InkWell(
                                      onTap: () => _openChat(friend),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                        child: Row(
                                          children: [
                                            TalkuAvatar(
                                              name: friend.name,
                                              radius: 21,
                                              isOnline: isOnline,
                                              showOnlineDot: true,
                                            ),
                                            const SizedBox(width: 11),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          friend.name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 14,
                                                            fontWeight: hasUnread
                                                                ? FontWeight
                                                                    .w700
                                                                : FontWeight
                                                                    .w600,
                                                          ),
                                                        ),
                                                      ),
                                                      if (friend.lastTime
                                                          .isNotEmpty) ...[
                                                        const SizedBox(width: 6),
                                                        Text(
                                                          friend.lastTime,
                                                          style: TextStyle(
                                                            fontSize: 11.5,
                                                            color: surface
                                                                .mutedText,
                                                            fontFeatures: const [
                                                              FontFeature
                                                                  .tabularFigures(),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          friend.lastMessage,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 12.5,
                                                            fontWeight: hasUnread
                                                                ? FontWeight
                                                                    .w600
                                                                : FontWeight
                                                                    .w400,
                                                            color: hasUnread
                                                                ? scheme
                                                                    .onSurface
                                                                : surface
                                                                    .mutedText,
                                                          ),
                                                        ),
                                                      ),
                                                      if (hasUnread) ...[
                                                        const SizedBox(width: 6),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 6,
                                                            vertical: 2,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: accent,
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                              999,
                                                            ),
                                                          ),
                                                          child: Text(
                                                            '${friend.unreadCount}',
                                                            style:
                                                                const TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontSize: 10.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ),
          ),

          // 3. Right main workspace pane
          Expanded(
            child: switch (_desktopTab) {
              _DesktopTab.connect => ConnectScreen(
                  key: const ValueKey('desktop-connect'),
                  isEmbedded: true,
                  onRequestsChanged: () {
                    if (SupabaseService.isReady) {
                      unawaited(_loadFromSupabase());
                    }
                  },
                  onFriendAdded: (friend) {
                    if (_friends.any((f) => f.id == friend.id)) return;
                    setState(() {
                      _friends.insert(0, friend);
                      _selectedFriend = friend;
                      _desktopTab = _DesktopTab.chats;
                    });
                  },
                ),
              _DesktopTab.profile => ProfileScreen(
                  key: const ValueKey('desktop-profile'),
                  isEmbedded: true,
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
              _DesktopTab.chats => _selectedFriend != null
                  ? ChatScreen(
                      key: ValueKey(_selectedFriend!.id),
                      partnerId: SupabaseService.isReady
                          ? _selectedFriend!.id
                          : null,
                      partnerName: _selectedFriend!.name,
                      isPartnerOnline: SupabaseService.isReady
                          ? _onlineIds.contains(_selectedFriend!.id)
                          : _selectedFriend!.isOnline,
                      showBackButton: false,
                    )
                  : ColoredBox(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Opacity(
                              opacity: 0.35,
                              child: SvgPicture.asset(
                                'assets/icons/talku_icon.svg',
                                width: 42,
                                height: 42,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Select a conversation',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: surface.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            },
          ),
        ],
      ),
    );
  }
}

class _DesktopRailButton extends StatelessWidget {
  const _DesktopRailButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.accent,
    required this.muted,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final Color accent;
  final Color muted;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? selectedBg : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 42,
            height: 42,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 22, color: selected ? accent : muted),
                if (badgeCount > 0)
                  Positioned(
                    right: 5,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: TalkuColors.coralRed,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeCount > 99 ? '99+' : '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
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
