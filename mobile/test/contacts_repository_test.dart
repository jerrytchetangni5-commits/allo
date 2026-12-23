import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/api_client.dart';
import 'package:allo/features/contacts/models/contact_models.dart';
import 'package:allo/features/contacts/repositories/contacts_repository.dart';

import 'http_test_client.dart';

ApiContactsRepository _repository(ScriptedHttpClient client) =>
    ApiContactsRepository(
      ApiClient(
        baseUrl: 'http://backend.test',
        accessToken: () async => 'jeton-test',
        httpClient: client,
      ),
    );

void main() {
  test('fetchDirectory lit contacts acceptés et demandes des deux sens', () async {
    final httpClient = ScriptedHttpClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/contacts');
      expect(request.headers['authorization'], 'Bearer jeton-test');
      return jsonResponse({
        'items': [
          {
            'id': 'u1',
            'username': 'nina',
            'prenom': 'Nina',
            'nom': 'Martin',
            'langue': 'en',
            'telephone': '+33600000002',
          },
        ],
        'incoming': [
          {
            'id': 'u2',
            'username': 'mateo',
            'prenom': 'Mateo',
            'nom': 'Alvarez',
            'langue': 'es',
          },
        ],
        'outgoing': [
          {'id': 'u3', 'username': 'lea', 'langue': 'fr'},
        ],
      });
    });

    final directory = await _repository(httpClient).fetchDirectory();

    expect(directory.accepted.single.displayName, 'Nina Martin');
    expect(directory.accepted.single.language, Language.en);
    expect(directory.accepted.single.username, 'nina');
    expect(directory.incoming.single.id, 'u2');
    expect(directory.outgoing.single.id, 'u3');
  });

  test('searchUsers encode la requête et mappe les relations', () async {
    final httpClient = ScriptedHttpClient((request) async {
      expect(request.url.path, '/api/users/search');
      expect(request.url.queryParameters['q'], 'zoé & co');
      return jsonResponse({
        'items': [
          {
            'id': 'u4',
            'username': 'zoe',
            'prenom': 'Zoé',
            'nom': 'Bernard',
            'langue': 'fr',
            'relation': 'none',
          },
          {
            'id': 'u5',
            'username': 'luc',
            'langue': 'en',
            'relation': 'pending_in',
          },
          {
            'id': 'u6',
            'username': 'max',
            'langue': 'es',
            'relation': 'pending_out',
          },
          {
            'id': 'u7',
            'username': 'sam',
            'langue': 'fr',
            'relation': 'contact',
          },
          {
            'id': 'u8',
            'username': 'guy',
            'langue': 'fr',
            'relation': 'blocked',
          },
        ],
      });
    });

    final results =
        await _repository(httpClient).searchUsers('zoé & co');

    expect(results.map((r) => r.relation), [
      ContactRelation.none,
      ContactRelation.pendingIn,
      ContactRelation.pendingOut,
      ContactRelation.contact,
      ContactRelation.blocked,
    ]);
    expect(results.first.contact.displayName, 'Zoé Bernard');
    expect(results.first.contact.language, Language.fr);
  });

  test('searchUsers ignore les requêtes de moins de deux caractères', () async {
    final httpClient = ScriptedHttpClient(
      (_) async => jsonResponse({'items': []}),
    );

    expect(await _repository(httpClient).searchUsers(' z '), isEmpty);
    expect(httpClient.requests, isEmpty);
  });

  test('addContact, acceptContact et removeContact appellent les bonnes routes', () async {
    final httpClient = ScriptedHttpClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/contacts') {
        expect(request.json, {'contact_user_id': 'u5'});
        return jsonResponse({'statut': 'en_attente'}, status: 201);
      }
      if (request.method == 'POST' &&
          request.url.path == '/api/contacts/u5/accept') {
        return jsonResponse({'statut': 'accepte'});
      }
      if (request.method == 'DELETE' &&
          request.url.path == '/api/contacts/u5') {
        return jsonResponse({}, status: 204);
      }
      if (request.method == 'POST' && request.url.path == '/api/contacts') {
        return jsonResponse({'statut': 'accepte'}, status: 201);
      }
      return jsonResponse({'detail': 'inattendu'}, status: 500);
    });
    final repo = _repository(httpClient);

    expect(await repo.addContact('u5'), AddContactOutcome.pending);
    await repo.acceptContact('u5');
    await repo.removeContact('u5');
    expect(httpClient.requests.map((r) => '${r.method} ${r.url.path}'), [
      'POST /api/contacts',
      'POST /api/contacts/u5/accept',
      'DELETE /api/contacts/u5',
    ]);
  });

  test('addContact signale une acceptation immédiate (demande réciproque)', () async {
    final httpClient = ScriptedHttpClient(
      (_) async => jsonResponse({'statut': 'accepte', 'relation': 'contact'}, status: 201),
    );

    expect(
      await _repository(httpClient).addContact('u5'),
      AddContactOutcome.accepted,
    );
  });

  test('une réponse d’erreur devient un AppFailure', () async {
    final httpClient = ScriptedHttpClient(
      (_) async => jsonResponse({'detail': 'bloqué'}, status: 403),
    );

    await expectLater(
      _repository(httpClient).addContact('u9'),
      throwsA(isA<AppFailure>()
          .having((e) => e.kind, 'kind', FailureKind.permissionDenied)),
    );
  });
}
