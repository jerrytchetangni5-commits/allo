import 'message.dart';
import 'profile.dart';

class Conversation {
  const Conversation({
    required this.id,
    required this.other,
    this.lastMessage,
  });

  final String id;
  final Profile? other;
  final Message? lastMessage;

  String get title => other?.displayName ?? 'Conversation';
}
