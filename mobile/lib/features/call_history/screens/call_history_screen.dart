import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/date_format.dart';
import 'package:allo/features/call_history/providers/call_history_providers.dart';
import 'package:allo/features/call_history/widgets/call_log_tile.dart';
import 'package:allo/features/contacts/screens/contacts_screen.dart';
import 'package:allo/shared/animations/list_item_appear.dart';
import 'package:allo/shared/models/call_log_entry.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/demo_badge.dart';
import 'package:allo/shared/widgets/underline_tabs.dart';

sealed class _HistoryRow {
  const _HistoryRow();
}

final class _DayRow extends _HistoryRow {
  const _DayRow(this.day);

  final DateTime day;
}

final class _EntryRow extends _HistoryRow {
  const _EntryRow(this.entry);

  final CallLogEntry entry;
}

/// Onglet 3 : journal des appels (passés, reçus, manqués) avec rappel rapide.
/// Le rappel ouvre le parcours d'appel du module Voix & Appels.
class CallHistoryScreen extends ConsumerWidget {
  const CallHistoryScreen({super.key});

  static String _emptyBody(CallFilter filter) => switch (filter) {
        CallFilter.all => 'Vos appels apparaîtront ici.',
        CallFilter.outgoing => 'Vous n’avez passé aucun appel.',
        CallFilter.incoming => 'Vous n’avez reçu aucun appel.',
        CallFilter.missed => 'Aucun appel manqué.',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(callHistoryControllerProvider);
    final controller = ref.read(callHistoryControllerProvider.notifier);

    final Widget body;
    if (state.list.isLoading) {
      body = const LoadingState(label: 'Chargement de l’historique…');
    } else if (state.list.hasError) {
      body = ErrorState(
        title: 'Historique indisponible',
        failure: state.list.failure!,
        onRetry: controller.reload,
      );
    } else if (state.visible.isEmpty) {
      body = EmptyState(title: 'Aucun appel', body: _emptyBody(state.filter));
    } else {
      final now = DateTime.now();
      final rows = <_HistoryRow>[];
      DateTime? lastDay;
      for (final entry in state.visible) {
        final day = dayOnly(entry.startedAt);
        if (lastDay == null || !isSameDay(day, lastDay)) rows.add(_DayRow(day));
        rows.add(_EntryRow(entry));
        lastDay = day;
      }
      body = ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AlloSpace.gutter,
          AlloSpace.sm,
          AlloSpace.sm,
          AlloSpace.xl,
        ),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          switch (row) {
            case _DayRow():
              return Padding(
                padding: const EdgeInsets.fromLTRB(0, AlloSpace.lg, 0, AlloSpace.xs),
                child: Semantics(
                  header: true,
                  child: Text(
                    formatDayLabel(row.day, now: now),
                    style: AlloText.sectionTitle.copyWith(color: AlloColors.mist),
                  ),
                ),
              );
            case _EntryRow():
              return ListItemAppear(
                index: index,
                child: Column(
                  children: [
                    CallLogTile(
                      entry: row.entry,
                      onRecall: () => callContact(
                        context,
                        ref,
                        row.entry.contact,
                        origin: CallOrigin.history,
                      ),
                    ),
                    const Divider(),
                  ],
                ),
              );
          }
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.gutter,
            AlloSpace.lg,
            AlloSpace.gutter,
            AlloSpace.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Historique', style: AlloText.display),
                ),
              ),
              const DemoBadge(),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AlloSpace.md),
          child: UnderlineTabs<CallFilter>(
            semanticLabel: 'Filtrer les appels',
            expand: true,
            tabs: const [
              UnderlineTab(value: CallFilter.all, label: 'Tous'),
              UnderlineTab(value: CallFilter.outgoing, label: 'Passés'),
              UnderlineTab(value: CallFilter.incoming, label: 'Reçus'),
              UnderlineTab(value: CallFilter.missed, label: 'Manqués'),
            ],
            selected: state.filter,
            onChanged: controller.setFilter,
          ),
        ),
        if (AlloConfig.isDemo)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AlloSpace.gutter,
              AlloSpace.xs,
              AlloSpace.gutter,
              0,
            ),
            child: Text(
              'Journal fictif : les appels simulés de cette session s’y ajoutent.',
              style: AlloText.caption.copyWith(color: AlloColors.mist),
            ),
          ),
        Expanded(child: body),
      ],
    );
  }
}
