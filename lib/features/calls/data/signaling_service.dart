import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/services/supabase_service.dart';

/// Exchanges WebRTC signaling messages (offer, answer, ICE candidates, hangup)
/// over Supabase Realtime Broadcast — no temporary signaling rows in Postgres.
class SignalingService {
  RealtimeChannel? _channel;
  String? _myId;

  Future<void> join({
    required String partnerId,
    required void Function(String event, Map<String, dynamic> payload) onSignal,
  }) async {
    final myId = SupabaseService.isReady
        ? SupabaseService.client.auth.currentUser?.id
        : null;
    if (myId == null) return;
    _myId = myId;

    await leave();
    final topic = 'room:call:${ChatRepository.pairKey(myId, partnerId)}';
    debugPrint('Talku Signaling joining topic: $topic');
    final channel = SupabaseService.client.channel(topic);

    const events = [
      'call-accepted',
      'offer',
      'answer',
      'ice-candidate',
      'hangup',
      'decline',
    ];

    for (final evt in events) {
      channel.onBroadcast(
        event: evt,
        callback: (payload) {
          if (payload['sender_id'] == myId) return;
          onSignal(evt, payload);
        },
      );
    }

    final ready = Completer<void>();
    channel.subscribe((status, error) {
      debugPrint('Talku Signaling status ($topic): $status ${error ?? ''}');
      if (ready.isCompleted) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        ready.complete();
      } else if (status == RealtimeSubscribeStatus.channelError ||
          status == RealtimeSubscribeStatus.timedOut) {
        ready.completeError(error ?? StateError('Signaling channel $status'));
      }
    });

    _channel = channel;
    await ready.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () {},
    );
  }

  Future<void> send(String event, Map<String, dynamic> data) async {
    final channel = _channel;
    final myId = _myId;
    if (channel == null || myId == null) return;

    final res = await channel.sendBroadcastMessage(
      event: event,
      payload: {
        ...data,
        'sender_id': myId,
      },
    );
    debugPrint('Talku Signaling send($event) -> $res');
  }

  Future<void> leave() async {
    final channel = _channel;
    _channel = null;
    await SupabaseService.removeChannel(channel);
  }
}
