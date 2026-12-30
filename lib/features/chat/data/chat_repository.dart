import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/utils/net_guard.dart';
import 'package:talku/features/chat/domain/chat_friend.dart';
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

/// Persisted chat customization (shared theme/emoji + personal nickname/mute).
class ConversationCustomization {
  const ConversationCustomization({
    this.themeColorValue,
    this.quickEmoji,
    this.nickname,
    this.isMuted = false,
  });

  final int? themeColorValue;
  final String? quickEmoji;
  final String? nickname;
  final bool isMuted;

  ConversationCustomization copyWith({
    int? themeColorValue,
    String? quickEmoji,
    String? nickname,
    bool? isMuted,
  }) {
    return ConversationCustomization(
      themeColorValue: themeColorValue ?? this.themeColorValue,
      quickEmoji: quickEmoji ?? this.quickEmoji,
      nickname: nickname ?? this.nickname,
      isMuted: isMuted ?? this.isMuted,
    );
  }
}

/// Handles Supabase 1-on-1 message queries, Realtime subscriptions,
/// read receipts, and private `chat-media` uploads + signed URLs.
class ChatRepository {
  static const String mediaBucket = 'chat-media';
  static const int _signedUrlTtlSeconds = 3600;
  static final Map<String, List<ChatMessage>> _conversationCache = {};
  static final Map<String, ({String url, DateTime expiresAt})> _signedUrlCache =
      {};
  static final Map<String, Future<String?>> _inFlightSignedUrls = {};
  static final Map<String, String> _draftCache = {};
  static final Map<String, ConversationCustomization> _customizationCache = {};
  static final Map<String, Map<String, String>> _reactionsCache = {};
  static List<ChatFriend>? _inboxCache;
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

  /// Returns cached inbox threads for instant stale-while-revalidate display.
  static List<ChatFriend>? getCachedInbox() {
    final items = _inboxCache;
    return items != null ? List<ChatFriend>.from(items) : null;
  }

  /// Updates the cached inbox threads.
  static void setCachedInbox(List<ChatFriend> items) {
    _inboxCache = List<ChatFriend>.from(items);
  }

  /// Reads an unsent message draft for [partnerId].
  static String getDraft(String partnerId) => _draftCache[partnerId] ?? '';

  /// Saves or clears an unsent message draft for [partnerId].
  static void setDraft(String partnerId, String text) {
    if (text.isEmpty) {
      _draftCache.remove(partnerId);
    } else {
      _draftCache[partnerId] = text;
    }
  }

  /// Clears in-memory conversation, inbox, draft, and signed-URL caches (called on sign-out).
  static void clearCache() {
    _conversationCache.clear();
    _signedUrlCache.clear();
    _inFlightSignedUrls.clear();
    _draftCache.clear();
    _customizationCache.clear();
    _reactionsCache.clear();
    _inboxCache = null;
  }

  static ConversationCustomization? getCachedCustomization(String partnerId) =>
      _customizationCache[partnerId];

  static Map<String, String>? getCachedReactions(String partnerId) {
    final map = _reactionsCache[partnerId];
    return map != null ? Map<String, String>.from(map) : null;
  }

  static void setCachedReactions(String partnerId, Map<String, String> map) {
    _reactionsCache[partnerId] = Map<String, String>.from(map);
  }

  /// Generates a client-side UUID for idempotent message sends and retries.
  String newMessageId() => _uuid.v4();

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

    final results = await Future.wait<List<dynamic>>([
      NetGuard.retryTransient(
        () => SupabaseService.client
            .from('messages')
            .select(
              'sender_id, receiver_id, content, media_type, read_at, created_at',
            )
            .or('sender_id.eq.$myId,receiver_id.eq.$myId')
            .order('created_at', ascending: false)
            .limit(200),
        op: 'inbox.messages',
        maxAttempts: 2,
      ),
      SupabaseService.client
          .from('calls')
          .select(
            'caller_id, callee_id, call_type, status, started_at, ended_at',
          )
          .or('caller_id.eq.$myId,callee_id.eq.$myId')
          .order('started_at', ascending: false)
          .limit(100)
          .timeout(NetGuard.readTimeout)
          .then<List<dynamic>>((v) => v, onError: (_) => const <dynamic>[]),
    ]);

    final rows = results[0];
    final callRows = results[1];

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

    final rows = await NetGuard.retryTransient(
      () => SupabaseService.client
          .from('messages')
          .select()
          .or(
            'and(sender_id.eq.$myId,receiver_id.eq.$partnerId),'
            'and(sender_id.eq.$partnerId,receiver_id.eq.$myId)',
          )
          .order('created_at', ascending: false)
          .limit(limit),
      op: 'chat.fetchMessages',
      maxAttempts: 2,
    );

    final ordered = rows.reversed.toList();
    final signedUrls = await Future.wait(
      ordered.map((row) {
        final path = row['media_url'] as String?;
        if (path == null || path.isEmpty) return Future<String?>.value(null);
        return getSignedMediaUrl(path);
      }),
    );

    final messages = <ChatMessage>[];
    for (var i = 0; i < ordered.length; i++) {
      messages.add(
        ChatMessage.fromJson(
          ordered[i],
          myUserId: myId,
          signedMediaUrl: signedUrls[i],
        ),
      );
    }
    return messages;
  }

  /// Subscribes to new messages, read receipts, and unsent deletions for this conversation.
  RealtimeChannel subscribeToConversation({
    required String partnerId,
    required void Function(ChatMessage message) onInsert,
    required void Function(String messageId) onRead,
    void Function(String messageId)? onDelete,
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
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final id = payload.oldRecord['id'] as String?;
            if (id != null && id.isNotEmpty) {
              onDelete?.call(id);
            }
          },
        )
        .subscribe();

    return channel;
  }

  /// Sends an idempotent text message to [partnerId].
  /// Passing [messageId] guarantees retries after transient timeouts never
  /// create duplicate messages (`23505` duplicate key is treated as success).
  Future<void> sendTextMessage({
    required String partnerId,
    required String content,
    String? messageId,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;
    final id = messageId ?? _uuid.v4();

    await NetGuard.retryTransient(
      () async {
        try {
          await SupabaseService.client.from('messages').insert({
            'id': id,
            'sender_id': myId,
            'receiver_id': partnerId,
            'content': content.trim(),
            'media_type': 'text',
          });
        } catch (e) {
          if (NetGuard.isDuplicateKey(e)) return;
          rethrow;
        }
      },
      op: 'chat.sendText',
      timeout: NetGuard.writeTimeout,
      maxAttempts: 2,
      correlationId: id,
    );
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
    String? messageId,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    final id = messageId ?? _uuid.v4();
    final storagePath = '$myId/$id.$extension';
    await SupabaseService.client.storage
        .from(mediaBucket)
        .uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: true),
        )
        .timeout(NetGuard.uploadTimeout);

    await NetGuard.retryTransient(
      () async {
        try {
          await SupabaseService.client.from('messages').insert({
            'id': id,
            'sender_id': myId,
            'receiver_id': partnerId,
            'content': content,
            'media_url': storagePath,
            'media_type': mediaType,
          });
        } catch (e) {
          if (NetGuard.isDuplicateKey(e)) return;
          rethrow;
        }
      },
      op: 'chat.sendMedia',
      timeout: NetGuard.writeTimeout,
      maxAttempts: 2,
      correlationId: id,
    );
  }

  /// Marks all unread messages received from [partnerId] as read.
  Future<void> markConversationRead(String partnerId) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    try {
      await SupabaseService.client
          .from('messages')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('sender_id', partnerId)
          .eq('receiver_id', myId)
          .isFilter('read_at', null)
          .timeout(NetGuard.writeTimeout);
    } catch (e) {
      NetGuard.logOp('chat.markRead', state: 'skipped', error: e);
    }
  }

  /// Unsends / deletes a message sent by the current user.
  Future<void> deleteMessage(String messageId) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;

    await SupabaseService.client
        .from('messages')
        .delete()
        .eq('id', messageId)
        .eq('sender_id', myId)
        .timeout(NetGuard.writeTimeout);
  }

  /// Generates or reuses a cached short-lived signed URL for private `chat-media`,
  /// deduplicating concurrent in-flight signing requests for the same path.
  Future<String?> getSignedMediaUrl(String storagePath) async {
    if (!SupabaseService.isReady) return null;
    final cached = _signedUrlCache[storagePath];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.url;
    }
    final inFlight = _inFlightSignedUrls[storagePath];
    if (inFlight != null) return inFlight;

    final future = () async {
      try {
        final url = await SupabaseService.client.storage
            .from(mediaBucket)
            .createSignedUrl(storagePath, _signedUrlTtlSeconds)
            .timeout(NetGuard.readTimeout);
        _signedUrlCache[storagePath] = (
          url: url,
          expiresAt: DateTime.now().add(const Duration(minutes: 45)),
        );
        return url;
      } catch (e) {
        NetGuard.logOp('chat.signUrl', state: 'failed', error: e);
        return null;
      } finally {
        _inFlightSignedUrls.remove(storagePath);
      }
    }();
    _inFlightSignedUrls[storagePath] = future;
    return future;
  }

  /// Fetches reactions for the given [messageIds]. Fails silently if the
  /// `message_reactions` migration has not been applied yet.
  Future<Map<String, String>> fetchReactions(
    String partnerId,
    List<String> messageIds,
  ) async {
    if (!SupabaseService.isReady || messageIds.isEmpty) return {};
    try {
      final rows = await SupabaseService.client
          .from('message_reactions')
          .select('message_id, emoji, updated_at')
          .inFilter('message_id', messageIds)
          .order('updated_at', ascending: true)
          .timeout(NetGuard.readTimeout);
      final map = <String, String>{};
      for (final row in rows) {
        final msgId = row['message_id'] as String?;
        final emoji = row['emoji'] as String?;
        if (msgId != null && emoji != null && emoji.isNotEmpty) {
          map[msgId] = emoji;
        }
      }
      _reactionsCache[partnerId] = Map<String, String>.from(map);
      return map;
    } catch (e) {
      NetGuard.logOp('chat.fetchReactions', state: 'skipped', error: e);
      return getCachedReactions(partnerId) ?? {};
    }
  }

  /// Persists or removes the current user's emoji reaction on [messageId].
  Future<void> setMessageReaction({
    required String messageId,
    required String? emoji,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;
    try {
      if (emoji == null || emoji.isEmpty) {
        await SupabaseService.client
            .from('message_reactions')
            .delete()
            .eq('message_id', messageId)
            .eq('user_id', myId)
            .timeout(NetGuard.writeTimeout);
      } else {
        await SupabaseService.client
            .from('message_reactions')
            .upsert({
              'message_id': messageId,
              'user_id': myId,
              'emoji': emoji,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
            .timeout(NetGuard.writeTimeout);
      }
    } catch (e) {
      NetGuard.logOp('chat.setReaction', id: messageId, state: 'skipped', error: e);
    }
  }

  /// Watches realtime reaction changes for messages in a conversation.
  RealtimeChannel? subscribeToReactions({
    required String partnerId,
    required bool Function(String messageId) isTrackedMessage,
    required void Function(String messageId, String? emoji) onChanged,
  }) {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return null;

    return SupabaseService.client
        .channel('reactions:${pairKey(myId, partnerId)}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'message_reactions',
          callback: (payload) {
            if (payload.eventType == PostgresChangeEvent.delete) {
              final msgId = payload.oldRecord['message_id'] as String?;
              if (msgId != null && isTrackedMessage(msgId)) {
                onChanged(msgId, null);
              }
              return;
            }
            final msgId = payload.newRecord['message_id'] as String?;
            final emoji = payload.newRecord['emoji'] as String?;
            if (msgId != null && isTrackedMessage(msgId)) {
              onChanged(msgId, emoji);
            }
          },
        )
        .subscribe();
  }

  /// Loads shared theme/emoji and personal nickname/mute settings in parallel.
  Future<ConversationCustomization> fetchCustomization(String partnerId) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) {
      return const ConversationCustomization();
    }
    final key = pairKey(myId, partnerId);
    final results = await Future.wait<Map<String, dynamic>?>([
      SupabaseService.client
          .from('conversation_settings')
          .select('theme_color_value, quick_emoji')
          .eq('pair_key', key)
          .maybeSingle()
          .timeout(NetGuard.readTimeout)
          .then<Map<String, dynamic>?>((v) => v, onError: (_) => null),
      SupabaseService.client
          .from('user_conversation_prefs')
          .select('nickname, is_muted')
          .eq('user_id', myId)
          .eq('partner_id', partnerId)
          .maybeSingle()
          .timeout(NetGuard.readTimeout)
          .then<Map<String, dynamic>?>((v) => v, onError: (_) => null),
    ]);

    final shared = results[0];
    final personal = results[1];
    final custom = ConversationCustomization(
      themeColorValue: (shared?['theme_color_value'] as num?)?.toInt(),
      quickEmoji: shared?['quick_emoji'] as String?,
      nickname: personal?['nickname'] as String?,
      isMuted: personal?['is_muted'] == true,
    );
    _customizationCache[partnerId] = custom;
    return custom;
  }

  /// Persists shared chat theme color & quick emoji for both participants.
  Future<void> saveSharedSettings({
    required String partnerId,
    required int themeColorValue,
    required String quickEmoji,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;
    final ids = [myId, partnerId]..sort();
    final key = '${ids[0]}_${ids[1]}';
    final current = _customizationCache[partnerId] ??
        const ConversationCustomization();
    _customizationCache[partnerId] = current.copyWith(
      themeColorValue: themeColorValue,
      quickEmoji: quickEmoji,
    );
    try {
      await SupabaseService.client
          .from('conversation_settings')
          .upsert({
            'pair_key': key,
            'user_a': ids[0],
            'user_b': ids[1],
            'theme_color_value': themeColorValue,
            'quick_emoji': quickEmoji,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .timeout(NetGuard.writeTimeout);
    } catch (e) {
      NetGuard.logOp('chat.saveSharedSettings', state: 'skipped', error: e);
    }
  }

  /// Persists the current user's personal nickname & mute preference for [partnerId].
  Future<void> savePersonalPrefs({
    required String partnerId,
    required String nickname,
    required bool isMuted,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return;
    final current = _customizationCache[partnerId] ??
        const ConversationCustomization();
    _customizationCache[partnerId] = current.copyWith(
      nickname: nickname,
      isMuted: isMuted,
    );
    try {
      await SupabaseService.client
          .from('user_conversation_prefs')
          .upsert({
            'user_id': myId,
            'partner_id': partnerId,
            'nickname': nickname,
            'is_muted': isMuted,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .timeout(NetGuard.writeTimeout);
    } catch (e) {
      NetGuard.logOp('chat.savePersonalPrefs', state: 'skipped', error: e);
    }
  }

  /// Subscribes to live shared chat theme & quick emoji updates from the partner.
  RealtimeChannel? subscribeToSharedSettings({
    required String partnerId,
    required void Function(int? themeColorValue, String? quickEmoji) onChanged,
  }) {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return null;
    final key = pairKey(myId, partnerId);

    return SupabaseService.client
        .channel('conv-settings:$key')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversation_settings',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'pair_key',
            value: key,
          ),
          callback: (payload) {
            final row = payload.newRecord;
            if (row.isEmpty) return;
            onChanged(
              (row['theme_color_value'] as num?)?.toInt(),
              row['quick_emoji'] as String?,
            );
          },
        )
        .subscribe();
  }
}
