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

  String? get _myId =>
      SupabaseService.isReady ? SupabaseService.client.auth.currentUser?.id : null;

  /// Joins `room:presence` and calls [onOnlineUsersChanged] with active user IDs.
  void joinPresence(void Function(Set<String> onlineUserIds) onOnlineUsersChanged) {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    _presenceChannel?.unsubscribe();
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
            await channel.track({'user_id': myId});
          }
        });

    _presenceChannel = channel;
  }

  /// Joins a typing Broadcast channel for a 1-on-1 conversation.
  void joinTypingChannel({
    required String partnerId,
    required void Function(bool isPartnerTyping) onPartnerTyping,
  }) {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    _typingChannel?.unsubscribe();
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
    await _typingChannel?.unsubscribe();
    _typingChannel = null;
  }

  Future<void> dispose() async {
    _typingClearTimer?.cancel();
    await _typingChannel?.unsubscribe();
    await _presenceChannel?.unsubscribe();
    _typingChannel = null;
    _presenceChannel = null;
  }
}
