import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/conversation/models/chat_items.dart';
import 'package:allo/features/conversation/widgets/date_separator.dart';
import 'package:allo/features/conversation/widgets/text_bubble.dart';
import 'package:allo/features/conversation/widgets/voice_note_bubble.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/contact.dart';

/// Liste des messages, du plus récent (en bas) au plus ancien. Défilement
/// intelligent : un message que j'envoie ramène toujours en bas ; un message
/// reçu ramène en bas seulement si je suis déjà en bas, sinon une pastille
/// « nouveaux messages » le signale sans me faire perdre ma place.
class MessageList extends StatefulWidget {
  const MessageList({
    super.key,
    required this.messages,
    required this.myUserId,
    required this.myName,
    required this.contact,
    required this.onRetry,
    this.myImageUrl,
  });

  /// Messages triés du plus ancien au plus récent.
  final List<ChatMessage> messages;
  final String myUserId;
  final String myName;
  final String? myImageUrl;
  final Contact contact;
  final ValueChanged<String> onRetry;

  @override
  State<MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<MessageList> {
  final ScrollController _scroll = ScrollController();
  int _unseen = 0;

  bool get _atBottom => !_scroll.hasClients || _scroll.offset < 80;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_unseen > 0 && _atBottom) setState(() => _unseen = 0);
    });
  }

  @override
  void didUpdateWidget(MessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.messages
        .map((m) => m.clientId ?? m.id)
        .toSet();
    final added = widget.messages
        .where((m) => !before.contains(m.clientId ?? m.id))
        .toList();
    if (added.isEmpty) return;
    final mineAdded = added.any((m) => m.isMine(widget.myUserId));
    final othersAdded = added.where((m) => !m.isMine(widget.myUserId)).length;
    if (mineAdded || _atBottom) {
      _scrollToBottom();
    } else {
      _unseen += othersAdded;
    }
  }

  void _scrollToBottom() {
    _unseen = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (context.reduceMotion) {
        _scroll.jumpTo(0);
      } else {
        _scroll.animateTo(
          0,
          duration: AlloMotion.base,
          curve: AlloMotion.emphasized,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = buildChatItems(widget.messages).reversed.toList();
    final indexByKey = <String, int>{
      for (var i = 0; i < items.length; i++) items[i].key: i,
    };

    return Stack(
      children: [
        ListView.builder(
          controller: _scroll,
          reverse: true,
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.lg,
            AlloSpace.sm,
            AlloSpace.lg,
            AlloSpace.md,
          ),
          itemCount: items.length,
          findChildIndexCallback: (key) {
            if (key is ValueKey<String>) return indexByKey[key.value];
            return null;
          },
          itemBuilder: (context, index) {
            final item = items[index];
            final Widget child;
            switch (item) {
              case DateSeparatorItem():
                child = DateSeparator(day: item.day);
              case MessageItem():
                final message = item.message;
                final mine = message.isMine(widget.myUserId);
                final Widget bubble = switch (message) {
                  TextMessage() => TextBubble(
                      message: message,
                      mine: mine,
                      onRetry: () => widget.onRetry(message.id),
                    ),
                  VoiceMessage() => VoiceNoteBubble(
                      message: message,
                      mine: mine,
                      senderName: mine ? widget.myName : widget.contact.displayName,
                      senderImageUrl:
                          mine ? widget.myImageUrl : widget.contact.avatarUrl,
                      onRetry: () => widget.onRetry(message.id),
                    ),
                };
                child = Padding(
                  padding: EdgeInsets.only(
                    top: item.startsGroup ? AlloSpace.md : AlloSpace.xs,
                  ),
                  child: Align(
                    alignment:
                        mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: index == 0 ? _Arrival(child: bubble) : bubble,
                  ),
                );
            }
            return KeyedSubtree(key: ValueKey<String>(item.key), child: child);
          },
        ),
        if (_unseen > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: AlloSpace.md,
            child: Center(
              child: Pressable(
                onPressed: () {
                  setState(_scrollToBottom);
                },
                semanticLabel:
                    '$_unseen nouveau${_unseen > 1 ? 'x' : ''} message${_unseen > 1 ? 's' : ''}, aller en bas',
                minSize: 40,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AlloSpace.lg,
                    vertical: AlloSpace.sm,
                  ),
                  decoration: BoxDecoration(
                    color: AlloColors.amber,
                    borderRadius: BorderRadius.circular(AlloRadius.pill),
                    boxShadow: AlloShadows.lift,
                  ),
                  child: Text(
                    '$_unseen nouveau${_unseen > 1 ? 'x' : ''} message${_unseen > 1 ? 's' : ''}',
                    style: AlloText.label.copyWith(color: AlloColors.ink),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Arrivée d'un message : fondu et léger glissement, une seule fois.
class _Arrival extends StatelessWidget {
  const _Arrival({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: AlloMotion.base,
      curve: AlloMotion.emphasized,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 8),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
