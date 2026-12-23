import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';

@immutable
class SettingsState {
  const SettingsState({
    this.savingLanguage = false,
    this.languageFailure,
    this.deletingVoice = false,
    this.voiceFailure,
    this.voiceNotice,
    this.signingOut = false,
    this.signOutFailure,
  });

  final bool savingLanguage;
  final AppFailure? languageFailure;
  final bool deletingVoice;
  final AppFailure? voiceFailure;

  /// Message de réussite renvoyé par le service (dit s'il y a eu confirmation serveur).
  final String? voiceNotice;
  final bool signingOut;
  final AppFailure? signOutFailure;

  SettingsState copyWith({
    bool? savingLanguage,
    AppFailure? languageFailure,
    bool clearLanguageFailure = false,
    bool? deletingVoice,
    AppFailure? voiceFailure,
    bool clearVoiceFailure = false,
    String? voiceNotice,
    bool clearVoiceNotice = false,
    bool? signingOut,
    AppFailure? signOutFailure,
    bool clearSignOutFailure = false,
  }) {
    return SettingsState(
      savingLanguage: savingLanguage ?? this.savingLanguage,
      languageFailure: clearLanguageFailure
          ? null
          : (languageFailure ?? this.languageFailure),
      deletingVoice: deletingVoice ?? this.deletingVoice,
      voiceFailure:
          clearVoiceFailure ? null : (voiceFailure ?? this.voiceFailure),
      voiceNotice: clearVoiceNotice ? null : (voiceNotice ?? this.voiceNotice),
      signingOut: signingOut ?? this.signingOut,
      signOutFailure: clearSignOutFailure
          ? null
          : (signOutFailure ?? this.signOutFailure),
    );
  }
}

/// Actions de l'onglet Paramètres. Les widgets n'appellent que ce contrôleur.
class SettingsController extends Notifier<SettingsState> {
  bool _alive = true;

  @override
  SettingsState build() {
    _alive = true;
    ref.onDispose(() => _alive = false);
    return const SettingsState();
  }

  /// Enregistre la langue principale. Le profil affiché ne change qu'une fois
  /// l'enregistrement réussi ; sinon l'ancienne valeur est conservée.
  Future<void> changeLanguage(Language language) async {
    final current = ref.read(profileProvider).value;
    if (current == null || current.language == language || state.savingLanguage) {
      return;
    }
    state = state.copyWith(savingLanguage: true, clearLanguageFailure: true);
    try {
      await ref.read(profileProvider.notifier).updateLanguage(language);
      if (_alive) state = state.copyWith(savingLanguage: false);
    } catch (error) {
      if (_alive) {
        state = state.copyWith(
          savingLanguage: false,
          languageFailure: AppFailure.from(error),
        );
      }
    }
  }

  /// Suppression définitive du profil vocal. Réussie UNIQUEMENT après la
  /// confirmation du repository (serveur, en mode réel) ; en cas d'échec, le
  /// statut précédent est conservé et l'erreur est affichée.
  Future<void> deleteVoiceProfile() async {
    final profile = ref.read(profileProvider).value;
    if (profile == null || state.deletingVoice) return;
    state = state.copyWith(
      deletingVoice: true,
      clearVoiceFailure: true,
      clearVoiceNotice: true,
    );
    try {
      final receipt = await ref
          .read(voiceProfileRepositoryProvider)
          .delete(voiceProfileId: profile.voiceProfileId);
      ref
          .read(voiceProfileStatusProvider.notifier)
          .set(VoiceProfileStatus.none);
      if (_alive) {
        state = state.copyWith(deletingVoice: false, voiceNotice: receipt.message);
      }
    } catch (error) {
      if (_alive) {
        state = state.copyWith(
          deletingVoice: false,
          voiceFailure: AppFailure.from(error),
        );
      }
    }
  }

  Future<void> signOut() async {
    if (state.signingOut) return;
    state = state.copyWith(signingOut: true, clearSignOutFailure: true);
    try {
      await ref.read(audioPlayerServiceProvider).stop();
      await ref.read(authSessionProvider.notifier).signOut();
      if (_alive) state = state.copyWith(signingOut: false);
    } catch (error) {
      if (_alive) {
        state = state.copyWith(
          signingOut: false,
          signOutFailure: AppFailure.from(error),
        );
      }
    }
  }
}

final settingsControllerProvider =
    NotifierProvider.autoDispose<SettingsController, SettingsState>(
  SettingsController.new,
);
