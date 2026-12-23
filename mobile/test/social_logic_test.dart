import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/utils/date_format.dart';
import 'package:allo/core/utils/text_search.dart';
import 'package:allo/core/utils/validators.dart';
import 'package:allo/data/demo/demo_social_data.dart';
import 'package:allo/core/services/voice_recorder_service.dart';
import 'package:allo/features/call_history/repositories/call_history_repository.dart';
import 'package:allo/features/contacts/models/contact_sorting.dart';
import 'package:allo/features/conversation/models/chat_items.dart';
import 'package:allo/features/conversation/models/message_dto.dart';
import 'package:allo/features/conversation/providers/conversation_controller.dart';
import 'package:allo/features/settings/models/profile_dto.dart';
import 'package:allo/features/settings/widgets/voice_profile_section.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/presence.dart';
import 'package:allo/shared/models/voice_note.dart';

import 'test_utils.dart';

TextMessage _text(
  String id,
  DateTime at, {
  String sender = 'me',
  MessageDelivery delivery = MessageDelivery.sent,
  String? clientId,
}) =>
    TextMessage(
      id: id,
      conversationId: 'c',
      senderId: sender,
      createdAt: at,
      delivery: delivery,
      text: id,
      language: Language.fr,
      clientId: clientId,
    );

void main() {
  configureAlloTests();
  final now = DateTime(2026, 12, 21, 15, 30); // un lundi

  group('validations', () {
    test('e-mail, téléphone, mot de passe, code', () {
      expect(Validators.email('lea@demo.allo'), isNull);
      expect(Validators.email('lea@demo'), isNotNull);
      expect(Validators.email(''), isNotNull);
      expect(Validators.normalizePhone('+33 (6) 12-34.56.78'), '+33612345678');
      expect(Validators.phone('+33 6 12 34 56 78'), isNull);
      expect(Validators.phone('0612345678'), isNotNull);
      expect(Validators.password('1234567'), isNotNull);
      expect(Validators.password('12345678'), isNull);
      expect(Validators.confirmPassword('a', 'b'), isNotNull);
      expect(Validators.confirmPassword('a', 'a'), isNull);
      expect(Validators.usernameOptional(''), isNull);
      expect(Validators.usernameOptional('ab'), isNotNull);
      expect(Validators.usernameOptional('lea.fontaine'), isNull);
      expect(Validators.otp('12345'), isNotNull);
      expect(Validators.otp('123456'), isNull);
    });
  });

  group('dates', () {
    test('libellés de jour, de liste et de présence', () {
      expect(formatTime(DateTime(2026, 1, 2, 9, 5)), '09:05');
      expect(formatDayLabel(DateTime(2026, 12, 21), now: now), 'Aujourd’hui');
      expect(formatDayLabel(DateTime(2026, 12, 20), now: now), 'Hier');
      expect(formatDayLabel(DateTime(2026, 12, 14), now: now), 'lun. 14 déc.');
      expect(formatListStamp(DateTime(2026, 12, 21, 9, 41), now: now), '09:41');
      expect(formatListStamp(DateTime(2026, 12, 20, 9), now: now), 'Hier');
      expect(formatListStamp(DateTime(2026, 12, 18, 10), now: now), 'ven.');
      expect(formatListStamp(DateTime(2026, 12, 1), now: now), '01/12/2026');
      expect(formatLastSeen(now.subtract(const Duration(seconds: 20)), now: now),
          'Vu à l’instant');
      expect(formatLastSeen(now.subtract(const Duration(minutes: 12)), now: now),
          'Vu il y a 12 min');
      expect(formatLastSeen(DateTime(2026, 12, 21, 9, 41), now: now),
          'Vu à 09:41');
      expect(formatLastSeen(DateTime(2026, 12, 20, 18, 3), now: now),
          'Vu hier à 18:03');
      expect(formatDateTimeShort(DateTime(2026, 12, 14, 10), now: now),
          '14 déc. à 10:00');
    });
  });

  group('recherche locale', () {
    test('insensible à la casse et aux accents, numéros par chiffres', () {
      expect(foldForSearch('Lucía Ferrer'), 'lucia ferrer');
      expect(matchesQuery('LUCIA', ['Lucía Ferrer']), isTrue);
      expect(matchesQuery('99800', [null, '+33639980001']), isTrue);
      expect(matchesQuery('zzz', ['Lucía']), isFalse);
      expect(matchesQuery('  ', ['x']), isTrue);
      expect(DemoSocialData.contacts.first.matches('mateo.alv'), isTrue);
    });

    test('contacts en ligne d’abord, puis hors ligne, puis inconnu', () {
      const a = Contact(id: 'a', displayName: 'Alice', language: Language.fr);
      const b = Contact(id: 'b', displayName: 'Bruno', language: Language.fr);
      const c = Contact(id: 'c', displayName: 'Chloé', language: Language.fr);
      const d = Contact(id: 'd', displayName: 'David', language: Language.fr);
      final presence = {
        'a': const PresenceInfo(PresenceState.offline),
        'b': const PresenceInfo(PresenceState.online),
        'd': const PresenceInfo(PresenceState.online),
      };
      final sorted = sortByPresence(
        [a, b, c, d],
        (id) => presence[id] ?? PresenceInfo.unknown,
      );
      expect(sorted.map((x) => x.id), ['b', 'd', 'a', 'c']);
    });
  });

  group('messages', () {
    test('séparateurs de jour et séries d’un même expéditeur', () {
      final items = buildChatItems([
        _text('1', DateTime(2026, 12, 20, 10)),
        _text('2', DateTime(2026, 12, 20, 10, 1)),
        _text('3', DateTime(2026, 12, 20, 10, 2), sender: 'other'),
        _text('4', DateTime(2026, 12, 21, 9)),
      ]);
      expect(items.length, 6);
      expect(items[0], isA<DateSeparatorItem>());
      expect((items[1] as MessageItem).startsGroup, isTrue);
      expect((items[2] as MessageItem).startsGroup, isFalse);
      expect((items[3] as MessageItem).startsGroup, isTrue);
      expect(items[4], isA<DateSeparatorItem>());
    });

    test('fusion : message optimiste remplacé, accusé jamais reculé', () {
      final optimistic = _text('local-c1', DateTime(2026, 12, 21, 10),
          delivery: MessageDelivery.sending, clientId: 'c1');
      final confirmed = _text('srv-1', DateTime(2026, 12, 21, 10),
          clientId: 'c1');
      var list = mergeMessage([optimistic], confirmed);
      expect(list.length, 1);
      expect(list.single.id, 'srv-1');

      final read = confirmed.withDelivery(MessageDelivery.read);
      list = mergeMessage([read], confirmed);
      expect(list.single.delivery, MessageDelivery.read);

      list = mergeMessage(
        [confirmed],
        confirmed.withDelivery(MessageDelivery.failed),
      );
      expect(list.single.delivery, MessageDelivery.failed);

      list = mergeMessage(
        [_text('b', DateTime(2026, 12, 21, 11))],
        _text('a', DateTime(2026, 12, 21, 10)),
      );
      expect(list.map((m) => m.id), ['a', 'b']);
    });

    test('forme d’onde : maximum de chaque fenêtre', () {
      final collector = PeakCollector();
      for (final level in [0.1, 0.9, 0.2, 0.4]) {
        collector.add(level);
      }
      expect(collector.peaks(2), [0.9, 0.4]);
      expect(collector.peaks(8).length, 8);
      expect(PeakCollector().peaks(4), [0.0, 0.0, 0.0, 0.0]);
    });
  });

  group('conversion des lignes du backend (schéma réel)', () {
    test('message texte et message vocal avec voice_messages embarqué', () {
      final text = MessageDto.fromRow({
        'id': 'm1',
        'conversation_id': 'c1',
        'sender_id': 'u2',
        'contenu': 'Hola',
        'langue_originale': 'es',
        'created_at': '2026-12-21T10:00:00Z',
      }) as TextMessage;
      expect(text.text, 'Hola');
      expect(text.translatedText, isNull);
      expect(text.delivery, MessageDelivery.sent);
      expect(text.language, Language.es);

      final voice = MessageDto.fromRow({
        'id': 'm2',
        'conversation_id': 'c1',
        'sender_id': 'u2',
        'contenu': '',
        'langue_originale': 'es',
        'created_at': '2026-12-21T10:00:00Z',
        'voice_messages': {
          'id': 'v2',
          'message_id': 'm2',
          'audio_original_url': 'voice-notes/u2/m2.m4a',
          'audio_traduit_url': 'voice-notes/u2/m2.traduit.m4a',
          'transcription': 'Hola',
          'traduction': 'Salut',
          'langue_originale': 'es',
          'langue_destination': 'fr',
          'statut': 'termine',
          'created_at': '2026-12-21T10:00:00Z',
        },
      }) as VoiceMessage;
      expect(voice.note.stage, VoiceStage.available);
      expect(voice.note.originalDuration, Duration.zero);
      expect(voice.note.peaks, isEmpty);
      expect(voice.note.peaksSimulated, isFalse);
      expect(voice.note.hasTranslation, isTrue);
      expect(voice.note.originalTranscript, 'Hola');
      expect(voice.note.translatedTranscript, 'Salut');
      expect(voice.note.originalAudio!.path, 'u2/m2.m4a');
      expect(voice.note.translatedAudio!.path, 'u2/m2.traduit.m4a');
    });

    test('étapes réelles et profil avec voice_profiles', () {
      expect(MessageDto.parseStage('erreur', hasTranslation: false),
          VoiceStage.failed);
      expect(MessageDto.parseStage('en_traitement', hasTranslation: false),
          VoiceStage.processing);
      expect(MessageDto.parseStage('termine', hasTranslation: true),
          VoiceStage.available);
      expect(MessageDto.parseStage(null, hasTranslation: true),
          VoiceStage.available);
      expect(MessageDto.parseStage(null, hasTranslation: false),
          VoiceStage.processing);

      final profile = ProfileDto.fromRow(
        {
          'id': 'u1',
          'prenom': 'Léa',
          'nom': 'Martin',
          'username': 'lea.martin',
          'langue': 'es',
        },
        voiceProfileRow: {
          'id': 'v1',
          'user_id': 'u1',
          'voicestudio_profile_id': 'vs1',
        },
      );
      expect(profile.displayName, 'Léa Martin');
      expect(profile.language, Language.es);
      expect(profile.voiceStatus, VoiceProfileStatus.ready);
      expect(profile.voiceProfileId, 'v1');
      expect(profile.voiceOnboardingRequired, isFalse);
      expect(
        ProfileDto.fromRow({'id': 'u2', 'prenom': 'X'})
            .voiceOnboardingRequired,
        isTrue,
      );
    });
  });

  group('échecs et états', () {
    test('codes HTTP du relais', () {
      expect(AppFailure.fromStatus(401).kind, FailureKind.unauthorized);
      expect(AppFailure.fromStatus(403).kind, FailureKind.permissionDenied);
      expect(AppFailure.fromStatus(404).kind, FailureKind.notFound);
      expect(AppFailure.fromStatus(503).kind, FailureKind.server);
      expect(AppFailure.fromStatus(400).statusCode, 400);
    });

    test('historique non configuré : erreur explicite, aucune route inventée', () async {
      await expectLater(
        UnconfiguredCallHistoryRepository().fetch(),
        throwsA(isA<AppFailure>()
            .having((e) => e.kind, 'kind', FailureKind.notConfigured)),
      );
    });

    test('états du profil vocal et des étapes de traitement', () {
      expect(
        VoiceProfileSection.uiStateFor(VoiceProfileStatus.none,
            profileAvailable: true),
        VoiceProfileUiState.notConfigured,
      );
      expect(
        VoiceProfileSection.uiStateFor(VoiceProfileStatus.processing,
            profileAvailable: true),
        VoiceProfileUiState.validating,
      );
      expect(
        VoiceProfileSection.uiStateFor(VoiceProfileStatus.ready,
            profileAvailable: true),
        VoiceProfileUiState.active,
      );
      expect(
        VoiceProfileSection.uiStateFor(VoiceProfileStatus.ready,
            profileAvailable: false),
        VoiceProfileUiState.unavailable,
      );
      expect(VoiceStage.transcribing.isWorking, isTrue);
      expect(VoiceStage.available.isWorking, isFalse);
      expect(VoiceStage.failed.isWorking, isFalse);
    });
  });
}

