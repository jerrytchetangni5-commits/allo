import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/shared/models/user_profile.dart';

/// Conversion d'une ligne `profiles` (hypothèse de schéma : voir
/// SupabaseSchema) en [UserProfile].
abstract final class ProfileDto {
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

  static UserProfile fromRow(Map<String, dynamic> row) {
    String? text(String key) {
      final value = row[key]?.toString();
      return (value == null || value.isEmpty) ? null : value;
    }

    final status = parseVoiceStatus(row[SupabaseSchema.profileVoiceStatus]);
    return UserProfile(
      id: row[SupabaseSchema.profileId].toString(),
      displayName: text(SupabaseSchema.profileDisplayName) ?? 'Utilisateur',
      username: text(SupabaseSchema.profileUsername),
      email: text(SupabaseSchema.profileEmail),
      phone: text(SupabaseSchema.profilePhone),
      language: Language.fromCode(text(SupabaseSchema.profileLanguage)) ??
          Language.fr,
      avatarUrl: text(SupabaseSchema.profileAvatarUrl),
      voiceStatus: status,
      voiceProfileId: text(SupabaseSchema.profileVoiceProfileId),
      voiceOnboardingRequired:
          row[SupabaseSchema.profileVoiceOnboardingRequired] == true ||
              (status == VoiceProfileStatus.none &&
                  row[SupabaseSchema.profileVoiceOnboardingRequired] == null),
    );
  }
}
