import 'package:http/http.dart' as http;

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/api_client.dart';
import 'package:allo/shared/models/voice_note.dart';

/// ADAPTATEUR de `POST /api/messages/voice`. Seul fichier qui connaît les noms
/// des champs multipart et le format de la réponse : tout est dans
/// [VoiceRelayContract] (à confirmer avec les Membres 1 et 2). Les widgets et
/// les repositories n'en savent rien.
///
/// Pipeline côté serveur : audio original → Deepgram Nova-3 → Gemini 3.x Flash →
/// VoiceStudio / PocketTTS → audio traduit. L'application ne parle qu'au relais.
class VoiceRelayGateway {
  VoiceRelayGateway(this._api);

  final ApiClient _api;

  /// Envoie la note au relais. Renvoie l'identifiant du message si le relais
  /// en fournit un. Lève une [AppFailure] si l'envoi échoue : aucune traduction
  /// n'est jamais supposée réussie.
  Future<String?> send({
    required String conversationId,
    required RecordedVoiceNote note,
    required String clientId,
    required Language senderLanguage,
    required Language recipientLanguage,
  }) async {
    if (!AlloConfig.hasRelayApi) {
      throw AppFailure.notConfigured('Le serveur relais');
    }
    final path = note.path;
    if (path == null) {
      throw const AppFailure(
        FailureKind.validation,
        'Aucun fichier audio à envoyer.',
      );
    }
    final file =
        await http.MultipartFile.fromPath(VoiceRelayContract.fieldAudio, path);
    final response = await _api.postMultipart(
      VoiceRelayContract.sendVoicePath,
      fields: {
        VoiceRelayContract.fieldConversationId: conversationId,
        VoiceRelayContract.fieldClientId: clientId,
        VoiceRelayContract.fieldSenderLanguage: senderLanguage.code,
        VoiceRelayContract.fieldRecipientLanguage: recipientLanguage.code,
        VoiceRelayContract.fieldDurationMs:
            note.duration.inMilliseconds.toString(),
      },
      files: [file],
    );
    return VoiceRelayContract.parseServerMessageId(response.jsonMap);
  }
}
