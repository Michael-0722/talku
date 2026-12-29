import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/services/supabase_service.dart';

/// Tracks global online users via Supabase Realtime Presence and per-chat
/// typing indicators via Supabase Realtime Broadcast.
class PresenceService {
  RealtimeChannel? _presenceChannel;
  RealtimeChannel? _typingChannel;
  Timer? _typingClearTimer;
  bool _isActiveStatusEnabled = true;
  bool _isSubscribed = false;

  bool get isActiveStatusEnabled => _isActiveStatusEnabled;

  String? get _myId =>
      SupabaseService.isReady ? SupabaseService.client.auth.currentUser?.id : null;

  /// Joins `room:presence` and calls [onOnlineUsersChanged] with active user IDs.
  void joinPresence(
    void Function(Set<String> onlineUserIds) onOnlineUsersChanged, {
    bool showActive = true,
  }) {
    final myId = _myId;
    _isActiveStatusEnabled = showActive;
    if (!SupabaseService.isReady || myId == null) return;

    unawaited(SupabaseService.removeChannel(_presenceChannel));
    _isSubscribed = false;
    final channel = SupabaseService.client.channel(
      'room:presence',
      opts: const RealtimeChannelConfig(key: ''),
    );

    void emitOnline() {
      final states = channel.presenceState();
      final ids = <String>{};
      for (final state in states) {
        for (final presence in state.presences) {
          final userId = presence.payload['user_id'] as String?;
          if (userId != null) ids.add(userId);
        }
      }
      onOnlineUsersChanged(ids);
    }

    channel
        .onPresenceSync((_) => emitOnline())
        .onPresenceJoin((_) => emitOnline())
        .onPresenceLeave((_) => emitOnline())
        .subscribe((status, _) async {
          if (status == RealtimeSubscribeStatus.subscribed) {
            _isSubscribed = true;
            if (_isActiveStatusEnabled) {
              await channel.track({'user_id': myId});
            }
          }
        });

    _presenceChannel = channel;
  }

  /// Toggles whether other users see the local user's green active dot.
  Future<void> setActiveStatus(bool enabled) async {
    _isActiveStatusEnabled = enabled;
    final myId = _myId;
    final channel = _presenceChannel;
    if (myId == null || channel == null || !_isSubscribed) return;

    if (enabled) {
      await channel.track({'user_id': myId});
    } else {
      await channel.untrack();
    }
  }

  /// Joins a typing Broadcast channel for a 1-on-1 conversation.
  void joinTypingChannel({
    required String partnerId,
    required void Function(bool isPartnerTyping) onPartnerTyping,
  }) {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    unawaited(SupabaseService.removeChannel(_typingChannel));
    final channel = SupabaseService.client
        .channel('room:typing:${ChatRepository.pairKey(myId, partnerId)}')
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            if (payload['user_id'] != partnerId) return;
            final typing = payload['is_typing'] == true;
            onPartnerTyping(typing);
          },
        )
        .subscribe();

    _typingChannel = channel;
  }

  /// Broadcasts the local user's typing state with automatic debounce reset.
  void sendTyping(bool isTyping) {
    final myId = _myId;
    final channel = _typingChannel;
    if (myId == null || channel == null) return;

    channel.sendBroadcastMessage(
      event: 'typing',
      payload: {'user_id': myId, 'is_typing': isTyping},
    );

    _typingClearTimer?.cancel();
    if (isTyping) {
      _typingClearTimer = Timer(const Duration(seconds: 3), () {
        channel.sendBroadcastMessage(
          event: 'typing',
          payload: {'user_id': myId, 'is_typing': false},
        );
      });
    }
  }

  Future<void> leaveTyping() async {
    _typingClearTimer?.cancel();
    final channel = _typingChannel;
    _typingChannel = null;
    await SupabaseService.removeChannel(channel);
  }

  Future<void> dispose() async {
    _typingClearTimer?.cancel();
    final typing = _typingChannel;
    final presence = _presenceChannel;
    _typingChannel = null;
    _presenceChannel = null;
    _isSubscribed = false;
    await SupabaseService.removeChannel(typing);
    await SupabaseService.removeChannel(presence);
  }
}
