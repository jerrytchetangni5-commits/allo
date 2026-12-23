import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';

/// Profil de l'utilisateur connecté.
@immutable
class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    required this.language,
    this.username,
    this.email,
    this.phone,
    this.avatarUrl,
    this.voiceStatus = VoiceProfileStatus.none,
    this.voiceProfileId,
    this.voiceOnboardingRequired = false,
  });

  final String id;
  final String displayName;
  final Language language;
  final String? username;
  final String? email;
  final String? phone;
  final String? avatarUrl;
  final VoiceProfileStatus voiceStatus;

  /// Identifiant du profil vocal côté relais (paramètre de `DELETE /api/voice/{id}`).
  final String? voiceProfileId;

  /// Vrai tant que le parcours vocal partagé (consentement, enregistrement)
  /// doit être suivi.
  final bool voiceOnboardingRequired;

  /// E-mail ou numéro, selon ce que le compte possède.
  String get contactLine => email ?? phone ?? '';

  UserProfile copyWith({
    String? displayName,
    Language? language,
    VoiceProfileStatus? voiceStatus,
    String? voiceProfileId,
    bool clearVoiceProfileId = false,
    bool? voiceOnboardingRequired,
  }) {
    return UserProfile(
      id: id,
      displayName: displayName ?? this.displayName,
      language: language ?? this.language,
      username: username,
      email: email,
      phone: phone,
      avatarUrl: avatarUrl,
      voiceStatus: voiceStatus ?? this.voiceStatus,
      voiceProfileId:
          clearVoiceProfileId ? null : (voiceProfileId ?? this.voiceProfileId),
      voiceOnboardingRequired:
          voiceOnboardingRequired ?? this.voiceOnboardingRequired,
    );
  }
}
