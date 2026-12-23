import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/utils/loadable.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/call_history/repositories/call_history_repository.dart';
import 'package:allo/features/contacts/providers/contacts_providers.dart';
import 'package:allo/shared/models/call_log_entry.dart';

final callHistoryRepositoryProvider = Provider<CallHistoryRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoCallHistoryRepository(ref.watch(demoBackendProvider));
  }
  final callsApi = ref.watch(callsApiProvider);
  final userId = ref.watch(currentUserIdProvider);
  if (callsApi == null || userId == null) {
    return UnconfiguredCallHistoryRepository();
  }
  final contacts = ref.watch(contactsRepositoryProvider);
  return RemoteCallHistoryRepository(
    callsApi: callsApi,
    userId: userId,
    loadContacts: contacts.fetchContacts,
  );
});

enum CallFilter { all, outgoing, incoming, missed }

@immutable
class CallHistoryState {
  const CallHistoryState({
    this.list = const Loadable.loading(),
    this.filter = CallFilter.all,
  });

  final Loadable<List<CallLogEntry>> list;
  final CallFilter filter;

  List<CallLogEntry> get all => list.data ?? const <CallLogEntry>[];

  List<CallLogEntry> get visible => switch (filter) {
        CallFilter.all => all,
        CallFilter.outgoing =>
          all.where((e) => e.direction == CallDirection.outgoing).toList(),
        CallFilter.incoming =>
          all.where((e) => e.direction == CallDirection.incoming).toList(),
        CallFilter.missed => all.where((e) => e.isMissed).toList(),
      };
}

class CallHistoryController extends Notifier<CallHistoryState> {
  int _generation = 0;

  @override
  CallHistoryState build() {
    final repository = ref.watch(callHistoryRepositoryProvider);
    final userId = ref.watch(currentUserIdProvider);
    final subscription =
        repository.changes.listen((_) => reload(silent: true));
    final callSubscription = ref
        .watch(callServiceProvider)
        .snapshots
        .listen((snapshot) {
      if (snapshot.phase == CallPhase.ended) reload(silent: true);
    });
    ref.onDispose(() {
      subscription.cancel();
      callSubscription.cancel();
      _generation++;
    });
    if (userId != null) {
      final generation = ++_generation;
      Future<void>.microtask(() => _load(generation));
    }
    return const CallHistoryState();
  }

  Future<void> _load(int generation, {bool silent = false}) async {
    try {
      final list = await ref.read(callHistoryRepositoryProvider).fetch();
      if (generation != _generation) return;
      state = CallHistoryState(list: Loadable.data(list), filter: state.filter);
    } catch (error) {
      if (generation != _generation) return;
      if (silent && state.list.hasData) return;
      state = CallHistoryState(
        list: Loadable.error(AppFailure.from(error)),
        filter: state.filter,
      );
    }
  }

  Future<void> reload({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent) state = CallHistoryState(filter: state.filter);
    await _load(generation, silent: silent);
  }

  void setFilter(CallFilter filter) {
    state = CallHistoryState(list: state.list, filter: filter);
  }
}

final callHistoryControllerProvider =
    NotifierProvider<CallHistoryController, CallHistoryState>(
  CallHistoryController.new,
);
