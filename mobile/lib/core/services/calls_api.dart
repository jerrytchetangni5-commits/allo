import 'package:flutter/foundation.dart';

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/api_client.dart';

/// Accès LiveKit d'un participant à un appel, délivré par le backend.
@immutable
class CallAccess {
  const CallAccess({
    required this.url,
    required this.token,
    required this.roomName,
  });

  final String url;
  final String token;
  final String roomName;

  bool get isValid => url.trim().isNotEmpty && token.trim().isNotEmpty;
}

/// Résultat d'une création d'appel ou d'une acceptation : l'identifiant de
/// l'appel et l'accès LiveKit du participant courant.
@immutable
class CallJoin {
  const CallJoin({required this.callId, required this.access});

  final String callId;
  final CallAccess access;
}

/// Client des routes `/calls` du backend FastAPI
/// (`backend/app/routers/calls.py`). Toute authentification et toute règle de
/// contact sont vérifiées côté serveur.
class CallsApi {
  CallsApi(this._client);

  final ApiClient _client;

  Future<CallJoin> startCall({
    required String receiverId,
    required bool translationRequested,
    Language? sourceLanguage,
    Language? targetLanguage,
  }) async {
    final response = await _client.post(
      CallsContract.callsPath,
      body: {
        CallsContract.fieldReceiverId: receiverId,
        CallsContract.fieldTranslationRequested: translationRequested,
        if (sourceLanguage != null)
          CallsContract.fieldSourceLanguage: sourceLanguage.code,
        if (targetLanguage != null)
          CallsContract.fieldTargetLanguage: targetLanguage.code,
      },
    );
    return _parseJoin(response);
  }

  /// Le destinataire accepte l'appel et reçoit son accès LiveKit.
  Future<CallAccess> acceptCall(String callId) async {
    final response = await _client.post(CallsContract.acceptPath(callId));
    return _parseJoin(response).access;
  }

  /// Demande un nouveau jeton pour une salle déjà rejointe (reconnexion).
  Future<CallAccess> refreshToken(String callId) async {
    final response = await _client.post(CallsContract.tokenPath(callId));
    return _parseJoin(response).access;
  }

  /// Change le statut d'un appel (`refuse`, `termine`, `manque`…).
  Future<void> updateStatus(String callId, String statut) async {
    await _client.patch(
      CallsContract.statusPath(callId),
      body: {CallsContract.fieldStatut: statut},
    );
  }

  Future<List<Map<String, dynamic>>> listCalls() async {
    final response = await _client.get(CallsContract.callsPath);
    final items = response.jsonMap?['items'];
    if (items is! List) return const [];
    return [
      for (final item in items)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<Map<String, dynamic>?> getCall(String callId) async {
    final response = await _client.get(CallsContract.callPath(callId));
    final call = response.jsonMap?['call'];
    return call is Map ? Map<String, dynamic>.from(call) : null;
  }

  CallJoin _parseJoin(ApiResponse response) {
    final json = response.jsonMap;
    final call = json?['call'];
    final livekit = json?['livekit'];
    if (json == null || call is! Map || livekit is! Map) {
      throw const AppFailure(
        FailureKind.contractPending,
        'Réponse d’appel inattendue du serveur.',
      );
    }
    final callMap = Map<String, dynamic>.from(call);
    final livekitMap = Map<String, dynamic>.from(livekit);
    final callId = callMap[SupabaseSchema.callId]?.toString() ?? '';
    final roomName =
        (callMap[SupabaseSchema.callRoomName] ?? livekitMap['room_name'])
                ?.toString() ??
            '';
    final url = livekitMap['url']?.toString() ?? '';
    final token = livekitMap['token']?.toString() ?? '';
    if (callId.isEmpty) {
      throw const AppFailure(
        FailureKind.contractPending,
        'Identifiant d’appel absent de la réponse du serveur.',
      );
    }
    return CallJoin(
      callId: callId,
      access: CallAccess(url: url, token: token, roomName: roomName),
    );
  }
}
