import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/features/settings/models/profile_dto.dart';
import 'package:allo/shared/models/contact.dart';

/// Conversion d'une ligne `profiles` en [Contact].
abstract final class ContactDto {
  static Contact fromProfileRow(Map<String, dynamic> row) {
    String? text(String key) {
      final value = row[key]?.toString();
      return (value == null || value.isEmpty) ? null : value;
    }

    return Contact(
      id: row[SupabaseSchema.profileId].toString(),
      displayName: ProfileDto.displayNameFromRow(row),
      language: Language.fromCode(text(SupabaseSchema.profileLanguage)) ??
          Language.fr,
      username: text(SupabaseSchema.profileUsername),
      phone: text(SupabaseSchema.profilePhone),
      avatarUrl: text(SupabaseSchema.profileAvatarUrl),
    );
  }
}
