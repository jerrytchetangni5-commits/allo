import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/audio_player_service.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/data/demo/demo_social_data.dart';
import 'package:allo/features/auth/models/auth_models.dart';
import 'package:allo/features/conversation/providers/voice_playback_controller.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/voice_note.dart';

import 'test_utils.dart';

DemoBackend _backend() =>
    DemoBackend(latency: const Duration(milliseconds: 10));

VoiceMessage _voice(String id) => VoiceMessage(
      id: id,
      conversationId: 'c',
      senderId: 'other',
      createdAt: DateTime(2026, 12, 21),
      delivery: MessageDelivery.read,
      note: VoiceNote(
        originalLanguage: Language.es,
        originalDuration: const Duration(seconds: 19),
        peaks: const [0.5],
        peaksSimulated: true,
        translatedLanguage: Language.fr,
        translatedDuration: const Duration(seconds: 20),
        originalAudio: const AudioRef.simulated('o'),
        translatedAudio: const AudioRef.simulated('t'),
      ),
    );

void main() {
  configureAlloTests();

  testWidgets('connexion, échec, inscription et déconnexion', (tester) async {
    final backend = _backend();
    await expectLater(
      () => settle(tester, backend.signInWithEmail('lea.fontaine@demo.allo', 'faux')),
      throwsA(isA<AppFailure>()
          .having((e) => e.kind, 'kind', FailureKind.invalidCredentials)),
    );
    final session = await settle(
      tester,
      backend.signInWithEmail(
        DemoSocialData.demoEmail,
        DemoSocialData.demoPassword,
      ),
    );
    expect(session.userId, DemoSocialData.meId);

    await settle(tester, backend.signOut());
    expect(backend.currentSession, isNull);

    final outcome = await settle(
      tester,
      backend.signUp(const SignUpData(
        displayName: 'Nina',
        password: 'motdepasse1',
        language: Language.en,
        email: 'nina@exemple.com',
      )),
    );
    expect(outcome, isA<SignedUp>());
    final profile = await settle(tester, backend.fetchMyProfile());
    expect(profile.voiceOnboardingRequired, isTrue);

    await expectLater(
      () => settle(
        tester,
        backend.signUp(const SignUpData(
          displayName: 'Autre',
          password: 'motdepasse1',
          language: Language.fr,
          email: 'nina@exemple.com',
        )),
      ),
      throwsA(isA<AppFailure>()
          .having((e) => e.kind, 'kind', FailureKind.userExists)),
    );
    backend.dispose();
  });

  testWidgets('code SMS de démonstration', (tester) async {
    final backend = _backend();
    await expectLater(
      () => settle(
        tester,
        backend.verifyOtp(
          phone: DemoSocialData.demoPhone,
          code: '000000',
          isSignUp: false,
        ),
      ),
      throwsA(isA<AppFailure>()
          .having((e) => e.kind, 'kind', FailureKind.otpInvalid)),
    );
    final session = await settle(
      tester,
      backend.verifyOtp(
        phone: DemoSocialData.demoPhone,
        code: DemoSocialData.demoOtp,
        isSignUp: false,
      ),
    );
    expect(session.userId, DemoSocialData.meId);
    backend.dispose();
  });

  testWidgets('texte : accusés puis réponse traduite ; échec puis reprise',
      (tester) async {
    final backend = _backend();
    await settle(
      tester,
      backend.signInWithEmail(
        DemoSocialData.demoEmail,
        DemoSocialData.demoPassword,
      ),
    );
    const conversation = 'conv-demo-mateo';

    final sent = await settle(
      tester,
      backend.sendText(
        conversationId: conversation,
        text: 'Bonjour',
        clientId: 'c1',
        language: Language.fr,
      ),
    );
    expect(sent.delivery, MessageDelivery.sent);
    await tester.pump(const Duration(seconds: 6));
    final messages = await settle(tester, backend.fetchMessages(conversation));
    expect(messages.firstWhere((m) => m.id == sent.id).delivery,
        MessageDelivery.read);
    final last = messages.last as TextMessage;
    expect(last.senderId, 'demo-mateo');
    expect(last.translatedText, isNotNull);

    await expectLater(
      () => settle(
        tester,
        backend.sendText(
          conversationId: conversation,
          text: 'test #echec',
          clientId: 'c2',
          language: Language.fr,
        ),
      ),
      throwsA(isA<AppFailure>()),
    );
    final retried = await settle(
      tester,
      backend.sendText(
        conversationId: conversation,
        text: 'test #echec',
        clientId: 'c2',
        language: Language.fr,
      ),
    );
    expect(retried.clientId, 'c2');
    backend.dispose();
  });

  testWidgets('notes vocales : traitement jusqu’à la disponibilité',
      (tester) async {
    final backend = _backend();
    await settle(
      tester,
      backend.signInWithEmail(
        DemoSocialData.demoEmail,
        DemoSocialData.demoPassword,
      ),
    );
    // La note de Lucía est « en cours de traitement » au démarrage.
    var lucia = await settle(tester, backend.fetchMessages('conv-demo-lucia'));
    expect((lucia.single as VoiceMessage).note.stage, VoiceStage.translating);
    await tester.pump(const Duration(seconds: 14));
    lucia = await settle(tester, backend.fetchMessages('conv-demo-lucia'));
    final note = (lucia.single as VoiceMessage).note;
    expect(note.stage, VoiceStage.available);
    expect(note.translatedAudio, isNotNull);

    // Une note envoyée par moi suit les mêmes étapes (simulées et signalées).
    final sent = await settle(
      tester,
      backend.sendVoice(
        conversationId: 'conv-demo-camille',
        note: const RecordedVoiceNoteStub().note,
        clientId: 'v1',
        senderLanguage: Language.fr,
        recipientLanguage: Language.fr,
      ),
    ) as VoiceMessage;
    expect(sent.note.stage, VoiceStage.transcribing);
    expect(sent.note.peaksSimulated, isTrue);
    await tester.pump(const Duration(seconds: 6));
    final after = await settle(tester, backend.fetchMessages('conv-demo-camille'));
    expect((after.last as VoiceMessage).note.stage, VoiceStage.available);
    backend.dispose();
  });

  testWidgets('suppression du profil vocal : jamais confirmée en démonstration',
      (tester) async {
    final backend = _backend();
    await settle(
      tester,
      backend.signInWithEmail(
        DemoSocialData.demoEmail,
        DemoSocialData.demoPassword,
      ),
    );
    final receipt = await settle(tester, backend.deleteVoiceProfile());
    expect(receipt.serverConfirmed, isFalse);
    final profile = await settle(tester, backend.fetchMyProfile());
    expect(profile.voiceProfileId, isNull);
    backend.dispose();
  });

  testWidgets('lecture : une seule piste, reprise et bascule de piste',
      (tester) async {
    final player = SimulatedAudioPlayerService();
    final container = ProviderContainer(
      overrides: [audioPlayerServiceProvider.overrideWithValue(player)],
    );
    final controller = container.read(voicePlaybackProvider.notifier);
    final a = _voice('a');
    final b = _voice('b');

    expect(resolveTrack(a, mine: false), VoiceTrack.translated);
    expect(resolveTrack(a, mine: true), VoiceTrack.original);

    await controller.toggle(a, mine: false);
    await tester.pump(const Duration(seconds: 2));
    expect(player.current.messageId, 'a');

    await controller.toggle(b, mine: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(player.current.messageId, 'b');
    expect(container.read(voicePlaybackProvider).fractions['a'],
        greaterThan(0.05));

    await controller.toggle(a, mine: false);
    await tester.pump(const Duration(seconds: 2));
    await controller.selectTrack(a, VoiceTrack.original, mine: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(player.current.track, VoiceTrack.original);
    expect(player.current.position.inMilliseconds, closeTo(3900, 500));

    await tester.pump(const Duration(seconds: 30));
    expect(player.current.messageId, isNull);
    expect(container.read(voicePlaybackProvider).fractions.containsKey('a'),
        isFalse);

    player.dispose();
    container.dispose();
  });
}

/// Note enregistrée factice pour les tests (aucun fichier).
class RecordedVoiceNoteStub {
  const RecordedVoiceNoteStub();

  RecordedVoiceNote get note => const RecordedVoiceNote(
        duration: Duration(seconds: 5),
        peaks: [0.2, 0.8, 0.4],
        simulated: true,
      );
}
