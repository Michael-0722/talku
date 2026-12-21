import 'package:intl/intl.dart';

enum ChatMessageType { text, image, audio, callEvent }

/// Message model supporting both Supabase `public.messages` rows and local demo items.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.isMe,
    required this.type,
    required this.timestamp,
    this.text = '',
    this.durationLabel = '',
    this.isRead = true,
    this.mediaPath,
    this.signedMediaUrl,
    this.createdAt,
  });

  final String id;
  final bool isMe;
  final ChatMessageType type;
  final String timestamp;
  final String text;
  final String durationLabel;
  final bool isRead;
  final String? mediaPath;
  final String? signedMediaUrl;
  final DateTime? createdAt;

  ChatMessage copyWith({
    bool? isRead,
    String? signedMediaUrl,
  }) {
    return ChatMessage(
      id: id,
      isMe: isMe,
      type: type,
      timestamp: timestamp,
      text: text,
      durationLabel: durationLabel,
      isRead: isRead ?? this.isRead,
      mediaPath: mediaPath,
      signedMediaUrl: signedMediaUrl ?? this.signedMediaUrl,
      createdAt: createdAt,
    );
  }

  factory ChatMessage.fromJson(
    Map<String, dynamic> json, {
    required String myUserId,
    String? signedMediaUrl,
  }) {
    final mediaType = (json['media_type'] as String?) ?? 'text';
    final createdRaw = json['created_at'] as String?;
    final created = createdRaw != null ? DateTime.tryParse(createdRaw)?.toLocal() : null;
    final timeStr = created != null ? DateFormat('h:mm a').format(created) : '';

    return ChatMessage(
      id: json['id'] as String,
      isMe: json['sender_id'] == myUserId,
      type: switch (mediaType) {
        'image' => ChatMessageType.image,
        'audio' => ChatMessageType.audio,
        _ => ChatMessageType.text,
      },
      timestamp: timeStr,
      text: (json['content'] as String?) ?? '',
      isRead: json['read_at'] != null,
      mediaPath: json['media_url'] as String?,
      signedMediaUrl: signedMediaUrl,
      createdAt: created,
    );
  }
}
