import 'package:allo/core/utils/date_format.dart';
import 'package:allo/shared/models/chat_message.dart';

/// Élément affiché dans la liste d'une conversation : un séparateur de jour
/// ou un message. La liste est construite en ordre chronologique.
sealed class ChatItem {
  const ChatItem();

  /// Clé stable : elle ne change pas quand un message optimiste est remplacé
  /// par sa version confirmée (même `clientId`).
  String get key;
}

final class DateSeparatorItem extends ChatItem {
  const DateSeparatorItem(this.day);

  final DateTime day;

  @override
  String get key => 'day-${day.year}-${day.month}-${day.day}';
}

final class MessageItem extends ChatItem {
  const MessageItem(this.message, {required this.startsGroup});

  final ChatMessage message;

  /// Premier message d'une série du même expéditeur : plus d'espace au-dessus.
  final bool startsGroup;

  @override
  String get key => 'msg-${message.clientId ?? message.id}';
}

/// Insère un séparateur à chaque changement de jour et marque le début des
/// séries d'un même expéditeur. [messages] doit être trié du plus ancien au
/// plus récent.
List<ChatItem> buildChatItems(List<ChatMessage> messages) {
  final items = <ChatItem>[];
  DateTime? lastDay;
  String? lastSender;
  for (final message in messages) {
    final day = dayOnly(message.createdAt);
    if (lastDay == null || !isSameDay(day, lastDay)) {
      items.add(DateSeparatorItem(day));
      lastSender = null;
    }
    items.add(MessageItem(message, startsGroup: message.senderId != lastSender));
    lastDay = day;
    lastSender = message.senderId;
  }
  return items;
}
