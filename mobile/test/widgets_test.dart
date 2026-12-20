import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/elapsed_clock.dart';
import 'package:allo/data/demo/demo_data.dart';
import 'package:allo/features/active_call/screens/active_call_screen.dart';
import 'package:allo/features/incoming_call/screens/incoming_call_screen.dart';
import 'package:allo/shared/widgets/language_selector.dart';
import 'package:allo/shared/widgets/live_status_pill.dart';

import 'test_utils.dart';

void main() {
  configureAlloTests();

  testWidgets('LanguageSelector change la langue choisie', (tester) async {
    var selected = Language.fr;
    await tester.pumpWidget(
      MaterialApp(
        theme: AlloTheme.build(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => LanguageSelector(
              selected: selected,
              onChanged: (language) => setState(() => selected = language),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ES'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(selected, Language.es);
    await tester.tap(find.text('EN'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(selected, Language.en);
  });

  testWidgets('LiveStatusPill affiche le libellé de chaque étape',
      (tester) async {
    for (final stage in PipelineStage.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AlloTheme.build(),
          home: Scaffold(body: Center(child: LiveStatusPill(stage: stage))),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(LiveStatusPill.labelFor(stage)), findsOneWidget);
    }
    expect(LiveStatusPill.labelFor(PipelineStage.speakingClone),
        'Diffusion voix clonée');
    expect(LiveStatusPill.labelFor(PipelineStage.reconnecting), 'Reconnexion…');
  });

  group('appel entrant', () {
    Future<MockCallService> pumpIncoming(WidgetTester tester) async {
      usePhoneScreen(tester);
      final service = MockCallService(clock: ManualClock());
      await service.handleIncomingEvent(DemoData.callers.first);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [callServiceProvider.overrideWithValue(service)],
          child: MaterialApp(
            theme: AlloTheme.build(),
            home: const IncomingCallScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      return service;
    }

    testWidgets('affiche l’appelant, les langues et le badge de traduction',
        (tester) async {
      final service = await pumpIncoming(tester);
      expect(find.text('Mateo Alvarez'), findsOneWidget);
      expect(find.text('Madrid, Espagne'), findsOneWidget);
      expect(find.text('Traduction vocale prête'), findsOneWidget);
      expect(find.text('Español'), findsOneWidget);
      service.dispose();
    });

    testWidgets('répondre avec traduction connecte l’appel traduit',
        (tester) async {
      final service = await pumpIncoming(tester);
      await tester.tap(find.text('Répondre avec traduction'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(service.current.phase, CallPhase.connecting);
      expect(service.current.translationEnabled, isTrue);
      service.dispose();
    });

    testWidgets('audio original connecte l’appel sans traduction',
        (tester) async {
      final service = await pumpIncoming(tester);
      await tester.tap(find.text('Audio original'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(service.current.phase, CallPhase.connecting);
      expect(service.current.translationEnabled, isFalse);
      service.dispose();
    });

    testWidgets('refuser met fin à la sonnerie', (tester) async {
      final service = await pumpIncoming(tester);
      await tester.tap(find.text('Refuser'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(service.current.phase, CallPhase.idle);
      service.dispose();
    });
  });

  testWidgets('appel en cours : pastille, bascules, langue et raccrochage',
      (tester) async {
    usePhoneScreen(tester);
    final service = MockCallService(
      clock: ManualClock(),
      script: const MockCallScript(dropAfter: null),
    );
    final call = DemoData.callers.first;
    await service.handleIncomingEvent(call);
    await service.acceptCall(call, withTranslation: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [callServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          theme: AlloTheme.build(),
          home: const ActiveCallScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Connexion…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.text('Écoute…'), findsOneWidget);
    expect(find.text('Niveaux simulés'), findsOneWidget);

    await tester.tap(find.text('Micro'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.current.micMuted, isTrue);
    expect(find.text('coupé'), findsOneWidget);

    await tester.tap(find.text('Traduction'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(service.current.translationEnabled, isFalse);
    expect(find.text('Audio original'), findsOneWidget);

    await tester.tap(find.text('Haut-parleur'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.current.speakerOn, isTrue);

    await tester.tap(find.text('EN'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.current.targetLanguage, Language.en);

    await tester.tap(find.text('Raccrocher'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.current.phase, CallPhase.ended);

    service.dispose();
  });
}
