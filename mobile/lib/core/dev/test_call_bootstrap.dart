import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/router/app_router.dart';
import 'package:allo/data/demo/demo_data.dart';
import 'package:allo/features/active_call/providers/active_call_controller.dart';

bool _lance = false;

/// Raccourci de développement : entrer directement dans un appel existant.
///
/// Sert à voir fonctionner la connexion LiveKit avant que le flux réel
/// (notification entrante ou création d'appel) ne soit câblé. Actif seulement
/// si `ALLO_TEST_CALL_ID` est fourni à la compilation ; sans lui, aucun effet.
void maybeStartTestCall(BuildContext context, WidgetRef ref) {
  final identifiant = AlloConfig.testCallId;
  if (identifiant.isEmpty || _lance) return;
  _lance = true;

  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final depart = DemoData.callers.first;
    final appel = IncomingCall(
      id: identifiant,
      caller: depart.caller,
      targetLanguage: Language.en,
      translationReady: true,
    );

    try {
      await ref.read(callServiceProvider).handleIncomingEvent(appel);
      await ref.read(callControllerProvider.notifier).accept(withTranslation: true);
      if (context.mounted) context.go(AlloRoutes.call);
    } catch (_) {
      // Un échec de connexion laisse l'utilisateur sur l'accueil : il verra
      // le message d'erreur du service dans les journaux.
      if (context.mounted) context.go(AlloRoutes.home);
    }
  });
}
