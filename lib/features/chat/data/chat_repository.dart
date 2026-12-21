import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/features/chat/domain/chat_message.dart';
import 'package:talku/services/supabase_service.dart';
import 'package:uuid/uuid.dart';

/// Latest message or call summary and unread count for a conversation thread.
class ConversationSummary {
  const ConversationSummary({
    required this.lastMessage,
    required this.lastTime,
    required this.unreadCount,
    this.lastTimestamp,
  });

  final String lastMessage;
  final String lastTime;
  final int unreadCount;
  final DateTime? lastTimestamp;
}

/// Handles Supabase 1-on-1 message queries, Realtime subscriptions,
/// read receipts, and private `chat-media` uploads + signed URLs.
class ChatRepository {
  static const String mediaBucket = 'chat-media';
  static const int _signedUrlTtlSeconds = 3600;
  static final Map<String, List<ChatMessage>> _conversationCache = {};
  static final Map<String, ({String url, DateTime expiresAt})> _signedUrlCache =
      {};
  final _uuid = const Uuid();

  /// Returns cached combined messages/call-events for instant frame-1 rendering.
  static List<ChatMessage>? getCachedMessages(String partnerId) {
    final items = _conversationCache[partnerId];
    return items != null ? List<ChatMessage>.from(items) : null;
  }

  /// Stores the latest combined messages/call-events for [partnerId].
  static void setCachedMessages(String partnerId, List<ChatMessage> items) {
    _conversationCache[partnerId] = List<ChatMessage>.from(items);
  }

  /// Clears in-memory conversation and signed-URL caches (called on sign-out).
  static void clearCache() {
    _conversationCache.clear();
    _signedUrlCache.clear();
  }

  String? get _myId =>
      SupabaseService.isReady ? SupabaseService.client.auth.currentUser?.id : null;

  static String _formatInboxTime(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(msgDay).inDays;
    if (diff <= 0) return DateFormat('h:mm a').format(dt);
    if (diff == 1) return 'Yesterday';
    if (diff < 7) return DateFormat('EEE').format(dt);
    return DateFormat('MMM d').format(dt);
  }

  /// Generates a deterministic channel key for a pair of users.
  static String pairKey(String a, String b) {
    final ids = [a, b]..sort();
    return '${ids[0]}_${ids[1]}';
  }

  /// Fetches the latest message or call preview, timestamp, and unread count per friend.
  Future<Map<String, ConversationSummary>> fetchConversationSummaries() async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return {};

    final rows = await SupabaseService.client
        .from('messages')
        .select('sender_id, receiver_id, content, media_type, read_at, created_at')
        .or('sender_id.eq.$myId,receiver_id.eq.$myId')
        .order('created_at', ascending: false)
        .limit(200);

    List<dynamic> callRows = const [];
    try {
      callRows = await SupabaseService.client
          .from('calls')
          .select('caller_id, callee_id, call_type, status, started_at, ended_at')
          .or('caller_id.eq.$myId,callee_id.eq.$myId')
          .order('started_at', ascending: false)
          .limit(100);
    } catch (_) {}

    final latestEvent = <String, ({DateTime time, String preview})>{};
    final unreadCounts = <String, int>{};

    for (final row in rows) {
      final sender = row['sender_id'] as String?;
      final receiver = row['receiver_id'] as String?;
      final partnerId = sender == myId ? receiver : sender;
      if (partnerId == null) continue;

      if (receiver == myId && row['read_at'] == null) {
        unreadCounts[partnerId] = (unreadCounts[partnerId] ?? 0) + 1;
      }

      if (!latestEvent.containsKey(partnerId)) {
        final mediaType = (row['media_type'] as String?) ?? 'text';
        final rawContent = (row['content'] as String?) ?? '';
        final isMe = sender == myId;
        final cleanText = _stripReplyPrefix(rawContent);
        final preview = switch (mediaType) {
          'image' => isMe ? 'You: Sent a photo' : 'Sent a photo',
          'audio' => isMe ? 'You: Sent the voice note' : 'Sent a voice note',
          _ => isMe ? 'You: $cleanText' : cleanText,
        };
        final createdRaw = row['created_at'] as String?;
        final created =
            (createdRaw != null ? DateTime.tryParse(createdRaw)?.toLocal() : null) ??
                DateTime.fromMillisecondsSinceEpoch(0);
        latestEvent[partnerId] = (time: created, preview: preview);
      }
    }

    for (final row in callRows) {
      final caller = row['caller_id'] as String?;
      final callee = row['callee_id'] as String?;
      final partnerId = caller == myId ? callee : caller;
      if (partnerId == null) continue;

      final startedRaw = row['started_at'] as String?;
      final started =
          startedRaw != null ? DateTime.tryParse(startedRaw)?.toLocal() : null;
      if (started == null) continue;

      final isVideo = row['call_type'] == 'video';
      final status = (row['status'] as String?) ?? 'ended';
      final endedRaw = row['ended_at'] as String?;
      final ended =
          endedRaw != null ? DateTime.tryParse(endedRaw)?.toLocal() : null;
      final callTime = (ended != null &&
              (status == 'ended' || status == 'missed' || status == 'declined'))
          ? ended
          : started;

      final existing = latestEvent[partnerId];
      if (existing != null && existing.time.isAfter(callTime)) continue;

      final typeCap = isVideo ? 'Video call' : 'Audio call';

      String callPreview;
      if (status == 'missed') {
        callPreview = 'Missed ${isVideo ? 'video' : 'audio'} call';
      } else if (status == 'declined') {
        callPreview = 'Declined ${isVideo ? 'video' : 'audio'} call';
      } else if (status == 'ringing') {
        callPreview = 'Calling (${isVideo ? 'video' : 'audio'})...';
      } else if (status == 'active') {
        callPreview = 'Ongoing ${isVideo ? 'video' : 'audio'} call';
      } else if (ended != null) {
        final diff = ended.difference(started);
        final dur = diff.inMinutes > 0
            ? '${diff.inMinutes}m'
            : '${diff.inSeconds.clamp(1, 59)}s';
        callPreview = '$typeCap ended · $dur';
      } else {
        callPreview = '$typeCap ended';
      }

      latestEvent[partnerId] = (time: callTime, preview: callPreview);
    }

    final result = <String, ConversationSummary>{};
    latestEvent.forEach((partnerId, entry) {
      final hasTime = entry.time.millisecondsSinceEpoch > 0;
      final timeLabel = hasTime ? _formatInboxTime(entry.time) : '';
      result[partnerId] = ConversationSummary(
        lastMessage: entry.preview,
        lastTime: timeLabel,
        unreadCount: unreadCounts[partnerId] ?? 0,
        lastTimestamp: hasTime ? entry.time : null,
      );
    });

    return result;
  }

  static String _stripReplyPrefix(String raw) {
    if (!raw.startsWith('↩ "')) return raw;
    final idx = raw.indexOf('"\n');
    if (idx == -1) return raw;
    return raw.substring(idx + 2);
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

  /// Unsends / deletes a message sent by the current user.
  Future<void> deleteMessage(String messageId) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    await SupabaseService.client
        .from('messages')
        .delete()
        .eq('id', messageId)
        .eq('sender_id', myId);
  }

  /// Generates or reuses a cached short-lived signed URL for private `chat-media`.
  Future<String?> getSignedMediaUrl(String storagePath) async {
    if (!SupabaseService.isReady) return null;
    final cached = _signedUrlCache[storagePath];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.url;
    }
    try {
      final url = await SupabaseService.client.storage
          .from(mediaBucket)
          .createSignedUrl(storagePath, _signedUrlTtlSeconds);
      _signedUrlCache[storagePath] = (
        url: url,
        expiresAt: DateTime.now().add(const Duration(minutes: 45)),
      );
      return url;
    } catch (_) {
      return null;
    }
  }
}
