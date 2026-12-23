import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/elapsed_clock.dart';
import 'package:allo/features/onboarding/models/onboarding_models.dart';
import 'package:allo/features/onboarding/providers/onboarding_controller.dart';
import 'package:allo/core/router/app_router.dart';
import 'package:allo/features/onboarding/screens/onboarding_screen.dart';
import 'package:allo/shared/animations/pressable.dart';

import 'test_utils.dart';

Finder _pressable(String label) => find.byWidgetPredicate(
      (widget) => widget is Pressable && widget.semanticLabel == label,
    );

void main() {
  configureAlloTests();

  testWidgets('onboarding : consentement, enregistrement, aperçu, validation',
      (tester) async {
    usePhoneScreen(tester);
    final clock = ManualClock();
    final voice = MockVoiceProfileService(
      clock: clock,
      latency: const Duration(milliseconds: 200),
    );
    final preview = MockVoicePreviewService(
      latency: const Duration(milliseconds: 100),
      clipDuration: const Duration(seconds: 3),
    );
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(path: '/', builder: (context, state) => const Text('Accueil test')),
        // La fin de l'onboarding renvoie vers l'accueil de l'application.
        GoRoute(
          path: AlloRoutes.home,
          builder: (context, state) => const Text('Accueil test'),
        ),
        GoRoute(
          path: '/onboarding',
          builder: (context, state) => const OnboardingScreen(),
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        voiceProfileServiceProvider.overrideWithValue(voice),
        voicePreviewServiceProvider.overrideWithValue(preview),
        recordingPolicyProvider.overrideWithValue(
          const RecordingPolicy(
            minimum: Duration(seconds: 2),
            target: Duration(seconds: 6),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AlloTheme.build(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    // Étape 1 : « Continuer » est inactif tant que le consentement manque.
    expect(find.text('Étape 1 sur 3'), findsOneWidget);
    await tester.tap(find.text('Continuer'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Étape 1 sur 3'), findsOneWidget);

    final consent = find.textContaining('J’ai compris');
    await tester.ensureVisible(consent);
    await tester.pump();
    await tester.tap(consent);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Continuer'));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('Étape 2 sur 3'), findsOneWidget);
    expect(find.text('Lisez à voix haute'), findsOneWidget);
    expect(find.text('Niveaux audio simulés (mode démonstration)'), findsOneWidget);

    // Étape 2 : enregistrer ; « Terminer » n'est actif qu'après la durée minimale.
    await tester.tap(_pressable('Démarrer l’enregistrement'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Enregistrement'), findsWidgets);
    expect(find.text('Terminer'), findsOneWidget);

    clock.advance(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('Terminer'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Écouter l’aperçu'), findsOneWidget);

    // Étape 3 : l'aperçu change de langue, puis on valide le profil.
    await tester.tap(find.text('Écouter l’aperçu'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('Étape 3 sur 3'), findsOneWidget);
    expect(find.textContaining('Bonjour, ravi de vous parler'), findsOneWidget);

    await tester.tap(find.text('ES'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.textContaining('Hola, encantado'), findsOneWidget);

    await tester.tap(find.text('Valider mon profil vocal'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Accueil test'), findsOneWidget);
    expect(
      container.read(voiceProfileStatusProvider),
      VoiceProfileStatus.ready,
    );

    container.dispose();
    voice.dispose();
    preview.dispose();
  });

  testWidgets('onboarding : permission micro refusée puis erreur affichée',
      (tester) async {
    usePhoneScreen(tester);
    final voice = MockVoiceProfileService(
      clock: ManualClock(),
      permission: MicPermission.denied,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [voiceProfileServiceProvider.overrideWithValue(voice)],
        child: MaterialApp(
          theme: AlloTheme.build(),
          home: const OnboardingScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    final consent = find.textContaining('J’ai compris');
    await tester.ensureVisible(consent);
    await tester.pump();
    await tester.tap(consent);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Continuer'));
    await tester.pump(const Duration(milliseconds: 800));

    await tester.tap(_pressable('Démarrer l’enregistrement'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('L’accès au micro est refusé'), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
    voice.dispose();
  });
}
