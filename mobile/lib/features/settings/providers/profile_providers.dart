import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/utils/loadable.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/settings/repositories/profile_repository.dart';
import 'package:allo/features/settings/repositories/voice_profile_repository.dart';
import 'package:allo/shared/models/user_profile.dart';

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoProfileRepository(ref.watch(demoBackendProvider));
  }
  return SupabaseProfileRepository(requireSupabase(ref).client);
});

final voiceProfileRepositoryProvider = Provider<VoiceProfileRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoVoiceProfileRepository(ref.watch(demoBackendProvider));
  }
  return RelayVoiceProfileRepository(ref.watch(apiClientProvider));
});

@immutable
class ProfileState {
  const ProfileState({this.profile = const Loadable.loading()});

  final Loadable<UserProfile> profile;

  UserProfile? get value => profile.data;
}

/// Profil de l'utilisateur connecté. Se recharge quand l'utilisateur change
/// et se tient synchronisé avec le statut vocal du module Voix & Appels.
class ProfileNotifier extends Notifier<ProfileState> {
  int _generation = 0;

  ProfileRepository get _repository => ref.read(profileRepositoryProvider);

  @override
  ProfileState build() {
    final auth = ref.watch(authSessionProvider);
    ref.watch(profileRepositoryProvider);
    ref.onDispose(() => _generation++);
    ref.listen<VoiceProfileStatus>(
      voiceProfileStatusProvider,
      (previous, next) => _onVoiceStatus(next),
    );
    if (auth is AuthSignedIn) {
      final generation = ++_generation;
      Future<void>.microtask(() => _load(generation));
      return const ProfileState();
    }
    return const ProfileState();
  }

  Future<void> _load(int generation) async {
    try {
      final profile = await _repository.fetchMyProfile();
      if (generation != _generation) return;
      state = ProfileState(profile: Loadable.data(profile));
      ref.read(voiceProfileStatusProvider.notifier).set(profile.voiceStatus);
    } catch (error) {
      if (generation != _generation) return;
      state = ProfileState(profile: Loadable.error(AppFailure.from(error)));
    }
  }

  /// Relit le profil (bouton « Réessayer », retour du parcours vocal…).
  Future<void> reload() async {
    final generation = ++_generation;
    state = const ProfileState();
    await _load(generation);
  }

  void _onVoiceStatus(VoiceProfileStatus status) {
    final current = state.value;
    if (current == null || current.voiceStatus == status) return;
    state = ProfileState(
      profile: Loadable.data(
        status == VoiceProfileStatus.none
            ? current.copyWith(voiceStatus: status, clearVoiceProfileId: true)
            : current.copyWith(
                voiceStatus: status,
                voiceOnboardingRequired: false,
              ),
      ),
    );
    unawaited(_repository.notifyVoiceStatusChanged(status).catchError((Object _) {}));
  }

  /// Enregistre la langue principale. En cas d'échec, le profil affiché reste
  /// celui d'avant et l'erreur est relayée à l'appelant.
  Future<void> updateLanguage(Language language) async {
    final updated = await _repository.updateLanguage(language);
    state = ProfileState(profile: Loadable.data(updated));
  }

  Future<void> updateDisplayName(String name) async {
    final updated = await _repository.updateDisplayName(name);
    state = ProfileState(profile: Loadable.data(updated));
  }
}

final profileProvider = NotifierProvider<ProfileNotifier, ProfileState>(
  ProfileNotifier.new,
);
