import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/shared/models/user_profile.dart';

/// Conversion d'une ligne `profiles` (+ éventuelle ligne `voice_profiles`) en
/// [UserProfile].
abstract final class ProfileDto {
  /// Nom affiché : `prenom nom`, à défaut `username`.
  static String displayNameFromRow(Map<String, dynamic> row) {
    String? text(String key) {
      final value = row[key]?.toString().trim();
      return (value == null || value.isEmpty) ? null : value;
    }

    final parts = <String>[
      if (text(SupabaseSchema.profilePrenom) case final prenom?) prenom,
      if (text(SupabaseSchema.profileNom) case final nom?) nom,
    ];
    if (parts.isNotEmpty) return parts.join(' ');
    return text(SupabaseSchema.profileUsername) ?? 'Utilisateur';
  }

  static VoiceProfileStatus parseVoiceStatus(Object? raw) {
    switch (raw?.toString()) {
      case 'ready':
        return VoiceProfileStatus.ready;
      case 'processing':
        return VoiceProfileStatus.processing;
      default:
        return VoiceProfileStatus.none;
    }
  }

  static UserProfile fromRow(
    Map<String, dynamic> row, {
    String? email,
    Map<String, dynamic>? voiceProfileRow,
  }) {
    String? text(String key) {
      final value = row[key]?.toString();
      return (value == null || value.isEmpty) ? null : value;
    }

    final hasVoiceProfile = voiceProfileRow != null;
    final status = hasVoiceProfile
        ? VoiceProfileStatus.ready
        : VoiceProfileStatus.none;
    final voiceProfileId = voiceProfileRow?[SupabaseSchema.voiceProfileId]
        ?.toString();
    return UserProfile(
      id: row[SupabaseSchema.profileId].toString(),
      displayName: displayNameFromRow(row),
      username: text(SupabaseSchema.profileUsername),
      email: email,
      phone: text(SupabaseSchema.profilePhone),
      language: Language.fromCode(text(SupabaseSchema.profileLanguage)) ??
          Language.fr,
      avatarUrl: text(SupabaseSchema.profileAvatarUrl),
      voiceStatus: status,
      voiceProfileId: (voiceProfileId == null || voiceProfileId.isEmpty)
          ? null
          : voiceProfileId,
      voiceOnboardingRequired: !hasVoiceProfile,
    );
  }
}
