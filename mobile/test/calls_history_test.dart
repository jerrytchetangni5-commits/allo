import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/api_client.dart';
import 'package:allo/core/services/calls_api.dart';
import 'package:allo/features/call_history/repositories/call_history_repository.dart';
import 'package:allo/shared/models/call_log_entry.dart';
import 'package:allo/shared/models/contact.dart';

import 'http_test_client.dart';

const _me = 'me-id';
const _nina = 'nina-id';
const _mateo = 'mateo-id';

ApiClient _api(ScriptedHttpClient client) => ApiClient(
      baseUrl: 'http://backend.test',
      accessToken: () async => 'jeton-test',
      httpClient: client,
    );

void main() {
  group('CallsApi', () {
    test('crée un appel et lit l’accès LiveKit', () async {
      final httpClient = ScriptedHttpClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/calls');
        expect(request.headers['authorization'], 'Bearer jeton-test');
        expect(request.json, {
          'receiver_id': _nina,
          'translation_requested': true,
          'source_language': 'fr',
          'target_language': 'en',
        });
        return jsonResponse({
          'call': {'id': 'call-1', 'room_name': 'allo-salle'},
          'livekit': {
            'url': 'wss://livekit.test',
            'token': 'lk-token',
            'room_name': 'allo-salle',
          },
        }, status: 201);
      });

      final join = await CallsApi(_api(httpClient)).startCall(
        receiverId: _nina,
        translationRequested: true,
        sourceLanguage: Language.fr,
        targetLanguage: Language.en,
      );

      expect(join.callId, 'call-1');
      expect(join.access.url, 'wss://livekit.test');
      expect(join.access.token, 'lk-token');
      expect(join.access.roomName, 'allo-salle');
      expect(join.access.isValid, isTrue);
    });

    test('acceptation, jeton et changement de statut utilisent les bonnes routes', () async {
      final httpClient = ScriptedHttpClient((request) async {
        final body = request.bodyBytes.isEmpty ? '' : request.body;
        if (request.url.path == '/calls/call-1/accept') {
          expect(request.method, 'POST');
          return jsonResponse({
            'call': {'id': 'call-1', 'room_name': 'salle-1'},
            'livekit': {'url': 'wss://lk', 'token': 't-accept'},
          });
        }
        if (request.url.path == '/calls/call-1/token') {
          expect(request.method, 'POST');
          return jsonResponse({
            'call': {'id': 'call-1', 'room_name': 'salle-1'},
            'livekit': {'url': 'wss://lk', 'token': 't-refresh'},
          });
        }
        if (request.url.path == '/calls/call-1/status') {
          expect(request.method, 'PATCH');
          expect(body, contains('"statut"'));
          expect(body, contains('refuse'));
          return jsonResponse({'call': {'id': 'call-1'}});
        }
        return jsonResponse({'detail': 'inattendu'}, status: 500);
      });
      final api = CallsApi(_api(httpClient));

      final accepted = await api.acceptCall('call-1');
      expect(accepted.token, 't-accept');
      expect(accepted.roomName, 'salle-1');

      final refreshed = await api.refreshToken('call-1');
      expect(refreshed.token, 't-refresh');

      await api.updateStatus('call-1', 'refuse');
      expect(httpClient.requests.length, 3);
    });

    test('liste et récupère les appels', () async {
      final httpClient = ScriptedHttpClient((request) async {
        if (request.url.path == '/calls') {
          return jsonResponse({
            'items': [
              {'id': 'call-1', 'statut': 'termine'},
            ],
          });
        }
        if (request.url.path == '/calls/call-1') {
          return jsonResponse({
            'call': {'id': 'call-1', 'statut': 'termine'},
          });
        }
        if (request.url.path == '/calls/inconnu') {
          return jsonResponse({'call': null});
        }
        return jsonResponse({'detail': 'introuvable'}, status: 404);
      });
      final api = CallsApi(_api(httpClient));

      final items = await api.listCalls();
      expect(items, hasLength(1));
      expect(items.single['id'], 'call-1');

      final call = await api.getCall('call-1');
      expect(call?['statut'], 'termine');
      expect(await api.getCall('inconnu'), isNull);
    });

    test('une erreur HTTP devient un AppFailure', () async {
      final httpClient = ScriptedHttpClient(
        (_) async => jsonResponse({'detail': 'non'}, status: 403),
      );
      final api = CallsApi(_api(httpClient));

      await expectLater(
        api.acceptCall('call-1'),
        throwsA(isA<AppFailure>()
            .having((e) => e.kind, 'kind', FailureKind.permissionDenied)),
      );
    });
  });

  group('RemoteCallHistoryRepository', () {
    RemoteCallHistoryRepository repository(
      ScriptedHttpClient httpClient, {
      List<Contact> contacts = const [],
    }) =>
        RemoteCallHistoryRepository(
          callsApi: CallsApi(_api(httpClient)),
          userId: _me,
          loadContacts: () async => contacts,
        );

    test('mappe les appels, contacts, directions, durées et traductions', () async {
      final httpClient = ScriptedHttpClient((request) async {
        expect(request.url.path, '/calls');
        if (request.headers['authorization'] != 'Bearer jeton-test') {
          return jsonResponse({'detail': 'non authentifié'}, status: 401);
        }
        return jsonResponse({
          'items': [
            {
              'id': 'call-out',
              'caller_id': _me,
              'receiver_id': _nina,
              'statut': 'termine',
              'date_debut': '2026-12-20T10:00:00Z',
              'duree': 65,
              'translation_enabled': true,
              'callee_language': 'en',
            },
            {
              'id': 'call-missed',
              'caller_id': _mateo,
              'receiver_id': _me,
              'statut': 'manque',
              'created_at': '2026-12-21T12:00:00Z',
              'translation_enabled': false,
              'caller_language': 'es',
            },
            {
              'id': 'call-in',
              'caller_id': _mateo,
              'receiver_id': _me,
              'statut': 'termine',
              'date_debut': '2026-12-19T08:30:00Z',
              'duree': 12,
              'translation_enabled': false,
            },
            {
              'id': 'call-other',
              'caller_id': 'x',
              'receiver_id': 'y',
              'statut': 'termine',
            },
          ],
        });
      });

      final entries = await repository(
        httpClient,
        contacts: const [
          Contact(
            id: _nina,
            displayName: 'Nina Martin',
            language: Language.en,
            username: 'nina',
          ),
        ],
      ).fetch();

      expect(entries.map((e) => e.id), ['call-missed', 'call-out', 'call-in']);

      final outgoing = entries.firstWhere((e) => e.id == 'call-out');
      expect(outgoing.direction, CallDirection.outgoing);
      expect(outgoing.contact.displayName, 'Nina Martin');
      expect(outgoing.duration, const Duration(seconds: 65));
      expect(outgoing.translated, isTrue);
      expect(outgoing.startedAt.toUtc(), DateTime.utc(2026, 12, 20, 10));

      final missed = entries.firstWhere((e) => e.id == 'call-missed');
      expect(missed.direction, CallDirection.missed);
      expect(missed.isMissed, isTrue);
      expect(missed.duration, isNull);
      expect(missed.translated, isFalse);
      // Inconnu des contacts : repli neutre avec la langue de l'appel.
      expect(missed.contact.displayName, 'Contact inconnu');
      expect(missed.contact.language, Language.es);

      final incoming = entries.firstWhere((e) => e.id == 'call-in');
      expect(incoming.direction, CallDirection.incoming);
      expect(incoming.duration, const Duration(seconds: 12));
      expect(incoming.translated, isFalse);
    });

    test('propage l’échec du chargement des appels', () async {
      final httpClient = ScriptedHttpClient(
        (_) async => jsonResponse({'detail': 'panne'}, status: 503),
      );

      await expectLater(
        repository(httpClient).fetch(),
        throwsA(isA<AppFailure>()
            .having((e) => e.kind, 'kind', FailureKind.server)),
      );
    });
  });

  test('historique non configuré : erreur notConfigured explicite', () async {
    await expectLater(
      UnconfiguredCallHistoryRepository().fetch(),
      throwsA(isA<AppFailure>()
          .having((e) => e.kind, 'kind', FailureKind.notConfigured)),
    );
  });
}
