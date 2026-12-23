import 'package:flutter/material.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/formatters.dart';

/// Nom de l'interlocuteur, langue parlée et durée de l'appel.
class CallHeader extends StatelessWidget {
  const CallHeader({super.key, required this.snapshot});

  final CallSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final caller = snapshot.call!.caller;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  caller.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AlloText.display.copyWith(fontSize: 30),
                ),
              ),
              const SizedBox(height: AlloSpace.xs),
              Text(
                'Parle ${caller.language.frenchName}',
                style: AlloText.body.copyWith(color: AlloColors.stone),
              ),
            ],
          ),
        ),
        const SizedBox(width: AlloSpace.md),
        Semantics(
          label: 'Durée de l’appel',
          value: spokenDuration(snapshot.elapsed),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: AlloSpace.sm),
              child: Text(formatClock(snapshot.elapsed), style: AlloText.timer),
            ),
          ),
        ),
      ],
    );
  }
}
