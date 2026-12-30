import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/chat/domain/chat_friend.dart';
import 'package:talku/features/connect/data/friendship_repository.dart';
import 'package:talku/features/profile/data/profile_repository.dart';
import 'package:talku/features/profile/domain/user_profile.dart';
import 'package:talku/services/supabase_service.dart';

/// Native, unboxed screen to add friends by name, email, or invite code.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.onFriendAdded,
    this.onRequestsChanged,
    this.initialQuery,
    this.isEmbedded = false,
  });

  final void Function(ChatFriend friend) onFriendAdded;
  final VoidCallback? onRequestsChanged;
  final String? initialQuery;
  final bool isEmbedded;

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
  final Set<String> _respondingIds = {};
  Timer? _searchDebounce;
  int _searchSeq = 0;
  bool _isSearching = false;
  bool _loadingRequests = false;
  String? _searchError;

  bool get _isCupertino =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.isReady) {
      _loadInitial();
      final preset = widget.initialQuery?.trim();
      if (preset != null && preset.isNotEmpty) {
        _searchController.text = preset;
        WidgetsBinding.instance.addPostFrameCallback((_) => _runSearch(preset));
      }
    } else {
      _searchController.text = widget.initialQuery?.trim().isNotEmpty == true
          ? widget.initialQuery!.trim()
          : 'Maya';
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() => _loadingRequests = true);
    try {
      final results = await Future.wait<dynamic>([
        _profileRepo.getMyProfile().then<dynamic>(
          (v) => v,
          onError: (_) => null,
        ),
        _friendshipRepo.getIncomingRequests(),
      ]);
      final profile = results[0] as UserProfile?;
      final requests = results[1] as List<FriendRequestItem>;
      if (!mounted) return;
      setState(() {
        if (profile != null && profile.inviteCode.isNotEmpty) {
          _myInviteCode = profile.inviteCode;
        }
        _incomingRequests = requests;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load friend requests.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingRequests = false);
    }
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    if (!SupabaseService.isReady) {
      setState(() {});
      return;
    }
    if (query.trim().isEmpty) {
      _searchSeq++;
      setState(() {
        _searchResults = [];
        _isSearching = false;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _isSearching = true;
      _searchError = null;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 280), () {
      unawaited(_runSearch(query));
    });
  }

  Future<void> _runSearch(String query) async {
    if (!SupabaseService.isReady) {
      setState(() {});
      return;
    }
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
        _searchError = null;
      });
      return;
    }
    final seq = ++_searchSeq;
    setState(() {
      _isSearching = true;
      _searchError = null;
    });
    try {
      final results = await _friendshipRepo.searchUsers(query);
      // Ignore stale out-of-order responses superseded by newer keystrokes.
      if (!mounted || seq != _searchSeq) return;
      setState(() => _searchResults = results);
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() => _searchError = 'Search timed out. Check connection.');
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _isSearching = false);
    }
  }

  Future<void> _sendRequestToProfile(UserProfile target) async {
    setState(() => _sentIds.add(target.id));
    try {
      await _friendshipRepo.sendRequest(target.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Request sent to ${target.displayName}'),
        ),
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
    if (_respondingIds.contains(item.friendshipId)) return;
    setState(() => _respondingIds.add(item.friendshipId));
    try {
      await _friendshipRepo.respondToRequest(
        friendshipId: item.friendshipId,
        accept: accept,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _respondingIds.remove(item.friendshipId));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update request. Try again.')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _respondingIds.remove(item.friendshipId);
      _incomingRequests.removeWhere(
        (r) => r.friendshipId == item.friendshipId,
      );
    });
    widget.onRequestsChanged?.call();
    if (accept) {
      widget.onFriendAdded(
        ChatFriend(
          id: item.requester.id,
          name: item.requester.displayName,
          handle: '',
          avatarColor: TalkuColors.deepEmerald,
          isOnline: true,
          lastMessage: 'You are now connected',
          lastTime: 'Now',
          unreadCount: 1,
        ),
      );
      if (!widget.isEmbedded && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final hasQuery = _searchController.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isEmbedded,
        leading: !widget.isEmbedded && _isCupertino
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(CupertinoIcons.chevron_back, size: 22),
              )
            : null,
        title: const Text('New connection'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          TextField(
            controller: _searchController,
            autofocus: false,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText: 'Name, email, or invite code',
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20,
                color: surface.mutedText,
              ),
              suffixIcon: _isSearching
                  ? const Padding(
                      padding: EdgeInsets.all(13),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : (hasQuery
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            _runSearch('');
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        )
                      : null),
            ),
          ),
          const SizedBox(height: 14),
          // Quiet inline invite-code row (no heavy boxed card)
          Row(
            children: [
              Text(
                'Your code: ',
                style: TextStyle(fontSize: 13, color: surface.mutedText),
              ),
              SelectableText(
                _myInviteCode,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _myInviteCode));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Code copied')),
                  );
                },
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: surface.accentText,
                ),
                child: const Text(
                  'Copy',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const Divider(height: 20),

          if (SupabaseService.isReady) ...[
            if (_searchError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  _searchError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: TalkuColors.coralRed,
                  ),
                ),
              )
            else if (!_isSearching && hasQuery && _searchResults.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No results for "${_searchController.text.trim()}"',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: surface.mutedText),
                ),
              ),
            for (final user in _searchResults)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    TalkuAvatar(name: user.displayName, radius: 21),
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
                            user.inviteCode,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: surface.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 34,
                      child: FilledButton(
                        onPressed: _sentIds.contains(user.id)
                            ? null
                            : () => _sendRequestToProfile(user),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(76, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: Text(
                          _sentIds.contains(user.id) ? 'Sent' : 'Add',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],

          if (_loadingRequests)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (_incomingRequests.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Requests',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: surface.mutedText,
              ),
            ),
            const SizedBox(height: 8),
            for (final req in _incomingRequests)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    TalkuAvatar(
                      name: req.requester.displayName,
                      radius: 21,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        req.requester.displayName,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _respondingIds.contains(req.friendshipId)
                          ? null
                          : () => _respond(req, false),
                      style: TextButton.styleFrom(
                        foregroundColor: surface.mutedText,
                      ),
                      child: const Text('Ignore'),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      height: 34,
                      child: FilledButton(
                        onPressed: _respondingIds.contains(req.friendshipId)
                            ? null
                            : () => _respond(req, true),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(76, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Accept'),
                      ),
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
