import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/services/notification_service.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';
import 'package:allo/core/utils/elapsed_clock.dart';
import 'package:allo/core/utils/formatters.dart';
import 'package:allo/data/demo/demo_data.dart';

import 'test_utils.dart';

const _call = IncomingCall(
  id: 'call-1',
  caller: CallParty(
    id: 'p-1',
    name: 'Mateo Alvarez',
    subtitle: 'Madrid, Espagne',
    language: Language.es,
  ),
  targetLanguage: Language.fr,
);

void main() {
  configureAlloTests();

  group('utilitaires', () {
    test('Language.fromCode accepte les variantes régionales', () {
      expect(Language.fromCode('es-ES'), Language.es);
      expect(Language.fromCode('EN'), Language.en);
      expect(Language.fromCode('de'), isNull);
      expect(Language.fromCode(null), isNull);
    });

    test('formatClock et formatClockPrecise', () {
      expect(formatClock(const Duration(seconds: 134)), '02:14');
      expect(formatClock(const Duration(seconds: 3725)), '1:02:05');
      expect(formatClockPrecise(const Duration(milliseconds: 12340)), '00:12.3');
    });

    test('le texte guidé dure ce que la politique d’enregistrement annonce', () {
      expect(DemoData.readingDuration, const Duration(seconds: 24));
    });
  });

  group('notifications', () {
    test('parseIncomingCallPayload lit une charge FCM valide', () {
      final call = parseIncomingCallPayload({
        'type': 'incoming_call',
        'call_id': 'c-42',
        'caller_name': 'Hannah Brooks',
        'caller_language': 'en-US',
        'target_language': 'fr',
        'translation_ready': 'false',
      });
      expect(call, isNotNull);
      expect(call!.id, 'c-42');
      expect(call.caller.language, Language.en);
      expect(call.targetLanguage, Language.fr);
      expect(call.translationReady, isFalse);
    });

    test('parseIncomingCallPayload ignore une charge inconnue ou incomplète', () {
      expect(parseIncomingCallPayload({'type': 'promo'}), isNull);
      expect(
        parseIncomingCallPayload({
          'type': 'incoming_call',
          'call_id': 'c-1',
          'caller_name': 'X',
          'caller_language': 'zz',
        }),
        isNull,
      );
    });

    test('DemoNotificationService relaie un appel simulé', () async {
      final service = DemoNotificationService();
      final received = <IncomingCall>[];
      final sub = service.incomingCallEvents.listen(received.add);
      service.simulatePush(_call);
      await Future<void>.delayed(Duration.zero);
      expect(received.single.id, 'call-1');
      expect(service.supportsSimulation, isTrue);
      await sub.cancel();
      service.dispose();
    });
  });

  group('niveaux audio', () {
    test('SimulatedLevelSource émet entre 0 et 1, puis retombe à 0',
        () async {
      final source = SimulatedLevelSource();
      final values = <double>[];
      final subscription = source.levels.listen(values.add);

      expect(source.isSimulated, isTrue);
      source.active = true;
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(values, isNotEmpty);
      expect(values.every((v) => v >= 0 && v <= 1), isTrue);
      expect(values.any((v) => v > 0.05), isTrue);

      source.active = false;
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(values.last, 0);

      await subscription.cancel();
      source.dispose();
    });
  });

  group('profil vocal', () {
    test('refuse l’envoi sans consentement explicite', () async {
      final service = MockVoiceProfileService(latency: Duration.zero);
      await expectLater(
        service.submitSample(
          const RecordedSample(
            duration: Duration(seconds: 20),
            isSimulated: true,
          ),
          consentGranted: false,
        ),
        throwsStateError,
      );
      service.dispose();
    });

    test('la suppression simulée ne prétend pas être confirmée par un serveur',
        () async {
      final service = MockVoiceProfileService();
      final receipt = await service.deleteProfile();
      expect(receipt.serverConfirmed, isFalse);
      expect(await service.fetchStatus(), VoiceProfileStatus.none);
      service.dispose();
    });

    test('le chronomètre suit l’horloge injectée, pause comprise', () async {
      final clock = ManualClock();
      final service = MockVoiceProfileService(clock: clock);
      await service.startRecording();
      clock.advance(const Duration(seconds: 4));
      await service.pauseRecording();
      clock.advance(const Duration(seconds: 10));
      expect(service.elapsed, const Duration(seconds: 4));
      await service.resumeRecording();
      clock.advance(const Duration(seconds: 2));
      final sample = await service.stopRecording();
      expect(sample.duration, const Duration(seconds: 6));
      expect(sample.isSimulated, isTrue);
      service.dispose();
    });

    testWidgets('l’aperçu simulé émet la progression puis se termine',
        (tester) async {
      final service = MockVoicePreviewService(
        latency: const Duration(milliseconds: 100),
        clipDuration: const Duration(seconds: 3),
      );
      final pending = service.prepare(Language.es);
      await tester.pump(const Duration(milliseconds: 200));
      final clip = await pending;
      expect(clip.isSimulated, isTrue);
      expect(clip.sampleText, contains('Hola'));

      final positions = <Duration>[];
      final done = Completer<void>();
      service.play(clip).listen(positions.add, onDone: done.complete);
      await tester.pump(const Duration(seconds: 4));
      expect(done.isCompleted, isTrue);
      expect(positions.last, clip.duration);
      service.dispose();
    });
  });

  group('MockCallService', () {
    testWidgets('déroule le pipeline, simule une coupure puis reconnecte',
        (tester) async {
      final service = MockCallService(
        clock: ManualClock(),
        script: const MockCallScript(
          dropAfter: Duration(seconds: 10),
          reconnectFor: Duration(seconds: 2),
        ),
      );
      final stages = <PipelineStage>[];
      service.snapshots.listen((s) {
        if (stages.isEmpty || stages.last != s.stage) stages.add(s.stage);
      });

      await service.handleIncomingEvent(_call);
      expect(service.current.phase, CallPhase.ringing);
      await service.acceptCall(_call, withTranslation: true);
      expect(service.current.phase, CallPhase.connecting);

      await tester.pump(const Duration(seconds: 14));

      expect(stages, [
        PipelineStage.connecting,
        PipelineStage.listening,
        PipelineStage.transcribing,
        PipelineStage.translating,
        PipelineStage.preparingVoice,
        PipelineStage.speakingClone,
        PipelineStage.listening,
        PipelineStage.reconnecting,
        PipelineStage.listening,
      ]);
      expect(service.current.phase, CallPhase.connected);

      await service.hangUp();
      expect(service.current.phase, CallPhase.ended);
      service.dispose();
    });

    testWidgets('changer de langue relance « Préparation de la voix »',
        (tester) async {
      final service = MockCallService(
        clock: ManualClock(),
        script: const MockCallScript(dropAfter: null),
      );
      await service.handleIncomingEvent(_call);
      await service.acceptCall(_call, withTranslation: true);
      await tester.pump(const Duration(milliseconds: 1700));
      expect(service.current.stage, PipelineStage.listening);

      await service.setTargetLanguage(Language.en);
      expect(service.current.targetLanguage, Language.en);
      expect(service.current.stage, PipelineStage.preparingVoice);

      await service.setTranslationEnabled(false);
      expect(service.current.stage, PipelineStage.originalAudio);

      await service.hangUp();
      service.dispose();
    });

    testWidgets('le chronomètre d’appel suit l’horloge injectée', (tester) async {
      final clock = ManualClock();
      final service = MockCallService(
        clock: clock,
        script: const MockCallScript(dropAfter: null),
      );
      await service.handleIncomingEvent(_call);
      await service.acceptCall(_call, withTranslation: true);
      await tester.pump(const Duration(milliseconds: 1700));

      clock.advance(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
      expect(service.current.elapsed, const Duration(seconds: 5));

      await service.hangUp();
      service.dispose();
    });

    testWidgets('un second appel est ignoré pendant un appel', (tester) async {
      final service = MockCallService(clock: ManualClock());
      await service.handleIncomingEvent(_call);
      await service.handleIncomingEvent(DemoData.callers[1]);
      expect(service.current.call!.id, 'call-1');
      await service.declineCall(_call);
      expect(service.current.phase, CallPhase.idle);
      service.dispose();
    });
  });
}
