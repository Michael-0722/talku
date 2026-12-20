import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/features/chat/domain/chat_message.dart';
import 'package:talku/services/supabase_service.dart';
import 'package:uuid/uuid.dart';

/// Latest message summary and unread count for a conversation thread.
class ConversationSummary {
  const ConversationSummary({
    required this.lastMessage,
    required this.lastTime,
    required this.unreadCount,
  });

  final String lastMessage;
  final String lastTime;
  final int unreadCount;
}

/// Handles Supabase 1-on-1 message queries, Realtime subscriptions,
/// read receipts, and private `chat-media` uploads + signed URLs.
class ChatRepository {
  static const String mediaBucket = 'chat-media';
  static const int _signedUrlTtlSeconds = 3600;
  final _uuid = const Uuid();

  String? get _myId =>
      SupabaseService.isReady ? SupabaseService.client.auth.currentUser?.id : null;

  /// Generates a deterministic channel key for a pair of users.
  static String pairKey(String a, String b) {
    final ids = [a, b]..sort();
    return '${ids[0]}_${ids[1]}';
  }

  /// Fetches the latest message preview, timestamp, and unread count per friend.
  Future<Map<String, ConversationSummary>> fetchConversationSummaries() async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return {};

    final rows = await SupabaseService.client
        .from('messages')
        .select('sender_id, receiver_id, content, media_type, read_at, created_at')
        .or('sender_id.eq.$myId,receiver_id.eq.$myId')
        .order('created_at', ascending: false)
        .limit(200);

    final latestRow = <String, Map<String, dynamic>>{};
    final unreadCounts = <String, int>{};

    for (final row in rows) {
      final sender = row['sender_id'] as String?;
      final receiver = row['receiver_id'] as String?;
      final partnerId = sender == myId ? receiver : sender;
      if (partnerId == null) continue;

      latestRow.putIfAbsent(partnerId, () => row);
      if (receiver == myId && row['read_at'] == null) {
        unreadCounts[partnerId] = (unreadCounts[partnerId] ?? 0) + 1;
      }
    }

    final result = <String, ConversationSummary>{};
    latestRow.forEach((partnerId, row) {
      final mediaType = (row['media_type'] as String?) ?? 'text';
      final content = (row['content'] as String?) ?? '';
      final isMe = row['sender_id'] == myId;
      final preview = switch (mediaType) {
        'image' => isMe ? 'You sent a photo' : 'Sent a photo',
        'audio' => isMe ? 'You sent a voice note' : 'Sent a voice note',
        _ => isMe ? 'You: $content' : content,
      };
      final createdRaw = row['created_at'] as String?;
      final created =
          createdRaw != null ? DateTime.tryParse(createdRaw)?.toLocal() : null;
      final timeLabel = created != null ? DateFormat.Hm().format(created) : '';

      result[partnerId] = ConversationSummary(
        lastMessage: preview,
        lastTime: timeLabel,
        unreadCount: unreadCounts[partnerId] ?? 0,
      );
    });

    return result;
  }

  /// Loads message history for the conversation with [partnerId].
  Future<List<ChatMessage>> fetchMessages({
    required String partnerId,
    int limit = 50,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return [];

    final rows = await SupabaseService.client
        .from('messages')
        .select()
        .or(
          'and(sender_id.eq.$myId,receiver_id.eq.$partnerId),'
          'and(sender_id.eq.$partnerId,receiver_id.eq.$myId)',
        )
        .order('created_at', ascending: false)
        .limit(limit);

    final messages = <ChatMessage>[];
    for (final row in rows.reversed) {
      final path = row['media_url'] as String?;
      String? signedUrl;
      if (path != null && path.isNotEmpty) {
        signedUrl = await getSignedMediaUrl(path);
      }
      messages.add(
        ChatMessage.fromJson(row, myUserId: myId, signedMediaUrl: signedUrl),
      );
    }
    return messages;
  }

  /// Subscribes to new messages and read-receipt updates for this conversation.
  RealtimeChannel subscribeToConversation({
    required String partnerId,
    required void Function(ChatMessage message) onInsert,
    required void Function(String messageId) onRead,
  }) {
    final myId = _myId!;
    final channel = SupabaseService.client
        .channel('messages:${pairKey(myId, partnerId)}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) async {
            final row = payload.newRecord;
            final sender = row['sender_id'] as String?;
            final receiver = row['receiver_id'] as String?;
            final belongsToChat =
                (sender == myId && receiver == partnerId) ||
                (sender == partnerId && receiver == myId);
            if (!belongsToChat) return;

            final path = row['media_url'] as String?;
            String? signedUrl;
            if (path != null && path.isNotEmpty) {
              signedUrl = await getSignedMediaUrl(path);
            }
            onInsert(
              ChatMessage.fromJson(
                row,
                myUserId: myId,
                signedMediaUrl: signedUrl,
              ),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final row = payload.newRecord;
            if (row['sender_id'] == myId &&
                row['receiver_id'] == partnerId &&
                row['read_at'] != null) {
              onRead(row['id'] as String);
            }
          },
        )
        .subscribe();

    return channel;
  }

  /// Sends a text message to [partnerId].
  Future<void> sendTextMessage({
    required String partnerId,
    required String content,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    await SupabaseService.client.from('messages').insert({
      'sender_id': myId,
      'receiver_id': partnerId,
      'content': content.trim(),
      'media_type': 'text',
    });
  }

  /// Uploads raw media bytes (image or audio) to private `chat-media` storage
  /// using `uploadBinary`, working across iOS, Android, and Web.
  Future<void> sendMediaMessage({
    required String partnerId,
    required Uint8List bytes,
    required String mediaType,
    String extension = 'jpg',
    String contentType = 'image/jpeg',
    String content = '',
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    final storagePath = '$myId/${_uuid.v4()}.$extension';
    await SupabaseService.client.storage.from(mediaBucket).uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: contentType),
        );

    await SupabaseService.client.from('messages').insert({
      'sender_id': myId,
      'receiver_id': partnerId,
      'content': content,
      'media_url': storagePath,
      'media_type': mediaType,
    });
  }

  /// Marks all unread messages received from [partnerId] as read.
  Future<void> markConversationRead(String partnerId) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    await SupabaseService.client
        .from('messages')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('sender_id', partnerId)
        .eq('receiver_id', myId)
        .isFilter('read_at', null);
  }

  /// Generates a short-lived signed URL for a private `chat-media` object.
  Future<String?> getSignedMediaUrl(String storagePath) async {
    if (!SupabaseService.isReady) return null;
    try {
      return await SupabaseService.client.storage
          .from(mediaBucket)
          .createSignedUrl(storagePath, _signedUrlTtlSeconds);
    } catch (_) {
      return null;
    }
  }
}
