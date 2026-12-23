import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/data/demo/demo_social_data.dart';
import 'package:allo/shared/models/call_log_entry.dart';
import 'package:allo/shared/models/contact.dart';

/// DÉMONSTRATION UNIQUEMENT : écoute le service d'appel simulé et ajoute les
/// appels terminés, refusés ou manqués au journal fictif. En mode réel, c'est
/// le backend qui journalise les appels (contrat à coordonner avec le Membre 2).
class DemoCallLogRecorder {
  DemoCallLogRecorder({required this.calls, required this.backend}) {
    _subscription = calls.snapshots.listen(_onSnapshot);
  }

  final CallService calls;
  final DemoBackend backend;
  late final StreamSubscription<CallSnapshot> _subscription;
  CallSnapshot? _previous;

  void _onSnapshot(CallSnapshot snapshot) {
    final previous = _previous;
    _previous = snapshot;
    final call = snapshot.call ?? previous?.call;
    if (call == null || previous == null) return;

    // Appel entrant refusé : journalisé comme manqué (non décroché).
    if (previous.phase == CallPhase.ringing &&
        snapshot.phase == CallPhase.idle) {
      _add(call, CallDirection.missed, duration: null, translated: false);
      return;
    }
    final finished = snapshot.phase == CallPhase.ended &&
        previous.phase != CallPhase.ended &&
        previous.phase != CallPhase.idle;
    if (finished) {
      final outgoing = call.id.startsWith('out-');
      _add(
        call,
        outgoing ? CallDirection.outgoing : CallDirection.incoming,
        duration: snapshot.elapsed,
        translated: snapshot.translationEnabled,
      );
    }
  }

  Contact _contactFor(IncomingCall call) {
    for (final contact in DemoSocialData.contacts) {
      if (contact.id == call.caller.id) return contact;
    }
    return Contact(
      id: call.caller.id,
      displayName: call.caller.name,
      language: call.caller.language,
    );
  }

  void _add(
    IncomingCall call,
    CallDirection direction, {
    required Duration? duration,
    required bool translated,
  }) {
    final now = DateTime.now();
    backend.addCallLogEntry(CallLogEntry(
      id: 'call-${now.microsecondsSinceEpoch}',
      contact: _contactFor(call),
      direction: direction,
      startedAt: now.subtract(duration ?? Duration.zero),
      duration: duration,
      translated: translated,
    ));
  }

  void dispose() => _subscription.cancel();
}

/// Actif uniquement en démonstration.
final demoCallLogRecorderProvider = Provider<DemoCallLogRecorder?>((ref) {
  if (!AlloConfig.isDemo) return null;
  final recorder = DemoCallLogRecorder(
    calls: ref.read(callServiceProvider),
    backend: ref.read(demoBackendProvider),
  );
  ref.onDispose(recorder.dispose);
  return recorder;
});
