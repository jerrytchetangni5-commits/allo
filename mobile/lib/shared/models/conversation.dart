import 'package:flutter/foundation.dart';

import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/contact.dart';

/// Conversation individuelle avec un contact.
@immutable
class Conversation {
  const Conversation({
    required this.id,
    required this.contact,
    required this.updatedAt,
    this.unreadCount = 0,
    this.lastMessage,
  });

  final String id;
  final Contact contact;
  final DateTime updatedAt;
  final int unreadCount;
  final ChatMessage? lastMessage;

  bool get hasUnread => unreadCount > 0;
}
