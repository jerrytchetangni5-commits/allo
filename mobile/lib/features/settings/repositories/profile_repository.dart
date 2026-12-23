import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/supabase_errors.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/features/settings/models/profile_dto.dart';
import 'package:allo/shared/models/user_profile.dart';

/// Profil de l'utilisateur connecté.
abstract class ProfileRepository {
  bool get isSimulated;

  Future<UserProfile> fetchMyProfile();

  /// Enregistre la langue principale dans la source de données.
  Future<UserProfile> updateLanguage(Language language);

  Future<UserProfile> updateDisplayName(String name);

  /// Informe la source de données d'un statut vocal décidé par le parcours du
  /// Membre 5. En mode réel, le backend est propriétaire du statut : l'appel
  /// ne fait rien et le profil est simplement relu.
  Future<void> notifyVoiceStatusChanged(VoiceProfileStatus status);
}

class DemoProfileRepository implements ProfileRepository {
  DemoProfileRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  Future<UserProfile> fetchMyProfile() => _backend.fetchMyProfile();

  @override
  Future<UserProfile> updateLanguage(Language language) =>
      _backend.updateLanguage(language);

  @override
  Future<UserProfile> updateDisplayName(String name) =>
      _backend.updateDisplayName(name);

  @override
  Future<void> notifyVoiceStatusChanged(VoiceProfileStatus status) async =>
      _backend.setVoiceStatus(status);
}

/// Supabase PostgreSQL. Hypothèses de schéma : SupabaseSchema (à confirmer
/// avec le Membre 3). Suppose que les règles RLS autorisent la modification
/// de sa propre ligne.
class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository(this._client);

  final sb.SupabaseClient _client;

  @override
  bool get isSimulated => false;

  String _requireUserId() {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AppFailure.unauthorized();
    return id;
  }

  @override
  Future<UserProfile> fetchMyProfile() async {
    final uid = _requireUserId();
    try {
      final row = await _client
          .from(SupabaseSchema.profilesTable)
          .select()
          .eq(SupabaseSchema.profileId, uid)
          .single();
      return ProfileDto.fromRow(row);
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  Future<UserProfile> _update(Map<String, dynamic> values) async {
    final uid = _requireUserId();
    try {
      final row = await _client
          .from(SupabaseSchema.profilesTable)
          .update(values)
          .eq(SupabaseSchema.profileId, uid)
          .select()
          .single();
      return ProfileDto.fromRow(row);
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<UserProfile> updateLanguage(Language language) =>
      _update({SupabaseSchema.profileLanguage: language.code});

  @override
  Future<UserProfile> updateDisplayName(String name) =>
      _update({SupabaseSchema.profileDisplayName: name.trim()});

  @override
  Future<void> notifyVoiceStatusChanged(VoiceProfileStatus status) async {}
}
