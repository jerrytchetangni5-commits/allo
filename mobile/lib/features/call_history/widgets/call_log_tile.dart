import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/date_format.dart';
import 'package:allo/core/utils/formatters.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/call_log_entry.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/contact_avatar.dart';

String callDirectionLabel(CallDirection direction) => switch (direction) {
      CallDirection.outgoing => 'Appel sortant',
      CallDirection.incoming => 'Appel reçu',
      CallDirection.missed => 'Appel manqué',
    };

/// Entrée du journal d'appels. Un appel manqué se distingue d'un coup d'œil :
/// nom, flèche et libellé en garance ; un appel abouti montre sa durée exacte.
class CallLogTile extends StatelessWidget {
  const CallLogTile({super.key, required this.entry, required this.onRecall});

  final CallLogEntry entry;
  final VoidCallback onRecall;

  @override
  Widget build(BuildContext context) {
    final missed = entry.isMissed;
    final tone = missed ? AlloColors.madderSoft : AlloColors.stone;
    final glyph = switch (entry.direction) {
      CallDirection.outgoing => AlloGlyph.callOut,
      CallDirection.incoming => AlloGlyph.callIn,
      CallDirection.missed => AlloGlyph.callMissed,
    };
    final when = formatDateTimeShort(entry.startedAt, now: DateTime.now());
    final duration = entry.duration;

    final summary = StringBuffer('${callDirectionLabel(entry.direction)}, '
        '${entry.contact.displayName}, $when');
    if (duration != null) summary.write(', durée ${spokenDuration(duration)}');
    if (entry.translated) summary.write(', appel traduit');

    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AlloSpace.md),
            child: Semantics(
              container: true,
              label: summary.toString(),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    ContactAvatar(
                      name: entry.contact.displayName,
                      imageUrl: entry.contact.avatarUrl,
                    ),
                    const SizedBox(width: AlloSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.contact.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AlloText.listTitle.copyWith(
                              color: missed
                                  ? AlloColors.madderSoft
                                  : AlloColors.bone,
                            ),
                          ),
                          const SizedBox(height: AlloSpace.xxs),
                          Row(
                            children: [
                              AlloIcon(glyph, size: 16, color: tone),
                              const SizedBox(width: AlloSpace.xs),
                              Flexible(
                                child: Text(
                                  '${callDirectionLabel(entry.direction)} · $when',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AlloText.caption.copyWith(color: tone),
                                ),
                              ),
                            ],
                          ),
                          if (duration != null || entry.translated)
                            Padding(
                              padding: const EdgeInsets.only(top: AlloSpace.xxs),
                              child: Wrap(
                                spacing: AlloSpace.md,
                                children: [
                                  if (duration != null)
                                    Text(
                                      'Durée ${formatClock(duration)}',
                                      style: AlloText.stamp
                                          .copyWith(color: AlloColors.mist),
                                    ),
                                  if (entry.translated)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const AlloIcon(
                                          AlloGlyph.translate,
                                          size: 14,
                                          color: AlloColors.amber,
                                        ),
                                        const SizedBox(width: AlloSpace.xs),
                                        Text(
                                          'Appel traduit',
                                          style: AlloText.caption.copyWith(
                                            color: AlloColors.amber,
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Pressable(
          onPressed: onRecall,
          semanticLabel: 'Rappeler ${entry.contact.displayName}',
          haptic: HapticKind.medium,
          minSize: AlloSpace.touch,
          child: const Padding(
            padding: EdgeInsets.all(AlloSpace.md),
            child: AlloIcon(AlloGlyph.phone, size: 22, color: AlloColors.bone),
          ),
        ),
      ],
    );
  }
}
