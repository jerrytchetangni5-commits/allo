import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/call_service.dart';

final callControllerProvider =
    NotifierProvider<CallController, CallSnapshot>(CallController.new);

/// État de l'appel exposé à l'interface (entrant et en cours). Il reflète
/// le [CallService] et lui transmet les commandes ; il ne navigue pas :
/// c'est le `CallCoordinator` qui s'en charge.
class CallController extends Notifier<CallSnapshot> {
  StreamSubscription<CallSnapshot>? _subscription;

  CallService get _service => ref.read(callServiceProvider);

  @override
  CallSnapshot build() {
    final service = ref.watch(callServiceProvider);
    _subscription = service.snapshots.listen((snapshot) => state = snapshot);
    ref.onDispose(() => _subscription?.cancel());
    return service.current;
  }

  Future<void> accept({required bool withTranslation}) async {
    final call = state.call;
    if (call == null) return;
    await _service.acceptCall(call, withTranslation: withTranslation);
  }

  Future<void> decline() async {
    final call = state.call;
    if (call == null) return;
    await _service.declineCall(call);
  }

  Future<void> toggleMicrophone() =>
      _service.setMicrophoneMuted(!state.micMuted);

  Future<void> toggleTranslation() =>
      _service.setTranslationEnabled(!state.translationEnabled);

  Future<void> toggleSpeaker() => _service.setSpeakerEnabled(!state.speakerOn);

  Future<void> setTargetLanguage(Language language) =>
      _service.setTargetLanguage(language);

  Future<void> hangUp() => _service.hangUp();
}
