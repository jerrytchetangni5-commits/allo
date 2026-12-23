import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/api_client.dart';
import 'package:allo/data/demo/demo_backend.dart';

/// Suppression du profil vocal. Une suppression n'est « réussie » qu'une fois
/// confirmée par le serveur : en cas d'échec, la méthode lève une [AppFailure]
/// et l'état précédent est conservé.
abstract class VoiceProfileRepository {
  bool get isSimulated;

  Future<DeletionReceipt> delete({required String? voiceProfileId});
}

/// DÉMONSTRATION : suppression locale simulée (le reçu le dit).
class DemoVoiceProfileRepository implements VoiceProfileRepository {
  DemoVoiceProfileRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  Future<DeletionReceipt> delete({required String? voiceProfileId}) =>
      _backend.deleteVoiceProfile();
}

/// `DELETE /api/voice/{id}` sur le relais FastAPI, qui transmet à VoiceStudio
/// et purge les métadonnées et le consentement. L'application n'appelle
/// jamais VoiceStudio directement.
class RelayVoiceProfileRepository implements VoiceProfileRepository {
  RelayVoiceProfileRepository(this._api);

  final ApiClient _api;

  @override
  bool get isSimulated => false;

  @override
  Future<DeletionReceipt> delete({required String? voiceProfileId}) async {
    if (!AlloConfig.hasRelayApi) {
      throw AppFailure.notConfigured('Le serveur relais');
    }
    final id = voiceProfileId;
    if (id == null || id.isEmpty) {
      throw const AppFailure(
        FailureKind.notFound,
        'Aucun profil vocal à supprimer.',
      );
    }
    // Lève une AppFailure si le serveur ne répond pas par un succès.
    await _api.delete(VoiceRelayContract.deleteVoicePath(id));
    return const DeletionReceipt(
      serverConfirmed: true,
      message: 'Votre profil vocal a été supprimé : le serveur a confirmé la '
          'suppression de l’empreinte vocale et du consentement.',
    );
  }
}
