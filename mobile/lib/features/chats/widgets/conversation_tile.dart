import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/date_format.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/chats/widgets/message_preview.dart';
import 'package:allo/features/contacts/providers/presence_provider.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/conversation.dart';
import 'package:allo/shared/widgets/contact_avatar.dart';
import 'package:allo/shared/widgets/unread_badge.dart';

/// Ligne de la liste des conversations. Une conversation non lue se reconnaît
/// à son trait ambre, à son nom plus marqué et à sa pastille de nombre.
class ConversationTile extends ConsumerWidget {
  const ConversationTile({
    super.key,
    required this.conversation,
    required this.myUserId,
    required this.onTap,
  });

  final Conversation conversation;
  final String myUserId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = conversation.contact;
    final presence = ref.watch(presenceOfProvider(contact.id));
    final unread = conversation.unreadCount;
    final last = conversation.lastMessage;
    final stamp = formatListStamp(conversation.updatedAt, now: DateTime.now());
    final mine = last?.isMine(myUserId) ?? false;

    final semantic = StringBuffer(contact.displayName);
    if (unread > 0) {
      semantic.write(', $unread message${unread > 1 ? 's' : ''} non lu${unread > 1 ? 's' : ''}');
    }
    semantic
      ..write('. ')
      ..write(describeMessage(last, mine: mine))
      ..write('. ')
      ..write(stamp);

    return Pressable(
      onPressed: onTap,
      semanticLabel: semantic.toString(),
      haptic: HapticKind.selection,
      minSize: AlloSize.listItemMin,
      focusRadius: AlloRadius.md,
      pressedScale: 0.985,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: unread > 0 ? AlloColors.amber : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.md,
            AlloSpace.md,
            0,
            AlloSpace.md,
          ),
          child: Row(
            children: [
              ContactAvatar(
                name: contact.displayName,
                imageUrl: contact.avatarUrl,
                presence: presence,
              ),
              const SizedBox(width: AlloSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            contact.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AlloText.listTitle.copyWith(
                              fontWeight:
                                  unread > 0 ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ),
                        const SizedBox(width: AlloSpace.sm),
                        Text(
                          stamp,
                          style: AlloText.stamp.copyWith(
                            color: unread > 0
                                ? AlloColors.amber
                                : AlloColors.mist,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AlloSpace.xxs),
                    Row(
                      children: [
                        Expanded(
                          child: MessagePreview(
                            message: last,
                            myUserId: myUserId,
                            emphasized: unread > 0,
                          ),
                        ),
                        if (unread > 0) ...[
                          const SizedBox(width: AlloSpace.sm),
                          UnreadBadge(unread),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
