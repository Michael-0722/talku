import 'package:flutter/material.dart';

/// Represents a friend / followed user and their latest chat summary.
class ChatFriend {
  const ChatFriend({
    required this.id,
    required this.name,
    required this.handle,
    required this.avatarColor,
    required this.isOnline,
    required this.lastMessage,
    required this.lastTime,
    this.unreadCount = 0,
  });

  final String id;
  final String name;
  final String handle;
  final Color avatarColor;
  final bool isOnline;
  final String lastMessage;
  final String lastTime;
  final int unreadCount;

  ChatFriend copyWith({
    String? lastMessage,
    String? lastTime,
    int? unreadCount,
  }) {
    return ChatFriend(
      id: id,
      name: name,
      handle: handle,
      avatarColor: avatarColor,
      isOnline: isOnline,
      lastMessage: lastMessage ?? this.lastMessage,
      lastTime: lastTime ?? this.lastTime,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}
