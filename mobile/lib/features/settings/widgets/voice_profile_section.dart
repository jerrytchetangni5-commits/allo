import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/core/router/voice_module_navigator.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/features/settings/providers/settings_controller.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_dialog.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// États du profil vocal affichés dans les paramètres.
enum VoiceProfileUiState { notConfigured, validating, active, unavailable }

/// Section « Profil vocal » : configurer, refaire, supprimer définitivement.
/// La suppression ne réussit qu'après confirmation du serveur ; en cas
/// d'échec, l'état précédent est conservé et l'erreur est expliquée.
/// L'enregistrement et le consentement restent dans le parcours du Membre 5.
class VoiceProfileSection extends ConsumerWidget {
  const VoiceProfileSection({super.key});

  static VoiceProfileUiState uiStateFor(
    VoiceProfileStatus status, {
    required bool profileAvailable,
  }) {
    if (!profileAvailable) return VoiceProfileUiState.unavailable;
    return switch (status) {
      VoiceProfileStatus.none => VoiceProfileUiState.notConfigured,
      VoiceProfileStatus.processing => VoiceProfileUiState.validating,
      VoiceProfileStatus.ready => VoiceProfileUiState.active,
    };
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAlloConfirm(
      context,
      title: 'Supprimer définitivement votre profil vocal ?',
      body: 'Votre empreinte vocale et votre consentement seront supprimés '
          'du serveur. Cette action est irréversible. Vous pourrez créer un '
          'nouveau profil vocal plus tard.',
      confirmLabel: 'Supprimer définitivement',
      destructive: true,
    );
    if (confirmed) {
      await ref.read(settingsControllerProvider.notifier).deleteVoiceProfile();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(voiceProfileStatusProvider);
    final profile = ref.watch(profileProvider).profile;
    final settings = ref.watch(settingsControllerProvider);
    final navigator = ref.read(voiceModuleNavigatorProvider);
    final uiState = uiStateFor(status, profileAvailable: !profile.hasError);

    final (String title, Color tone, String body) = switch (uiState) {
      VoiceProfileUiState.notConfigured => (
          'Profil vocal non configuré',
          AlloColors.bone,
          'Créez votre profil vocal pour que vos messages et vos appels '
              'soient restitués dans votre propre voix.',
        ),
      VoiceProfileUiState.validating => (
          'Profil vocal en cours de validation',
          AlloColors.amber,
          'Votre voix est en cours de préparation. Cela peut prendre quelques '
              'instants.',
        ),
      VoiceProfileUiState.active => (
          'Profil vocal actif',
          AlloColors.verdigris,
          'Votre voix est utilisée pour restituer vos traductions, avec votre '
              'consentement.',
        ),
      VoiceProfileUiState.unavailable => (
          'Profil vocal indisponible',
          AlloColors.madderSoft,
          'L’état de votre profil vocal n’a pas pu être chargé. Réessayez '
              'plus tard.',
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (uiState == VoiceProfileUiState.active) ...[
              AlloIcon(AlloGlyph.check, size: 20, color: tone),
              const SizedBox(width: AlloSpace.sm),
            ],
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(title, style: AlloText.heading.copyWith(color: tone)),
              ),
            ),
          ],
        ),
        const SizedBox(height: AlloSpace.xs),
        Text(body, style: AlloText.body.copyWith(color: AlloColors.stone)),
        if (uiState == VoiceProfileUiState.validating) ...[
          const SizedBox(height: AlloSpace.md),
          const SizedBox(width: 160, child: ThreadProgress()),
        ],
        const SizedBox(height: AlloSpace.lg),
        if (uiState == VoiceProfileUiState.notConfigured)
          AlloButton(
            label: 'Configurer mon profil vocal',
            onPressed: () =>
                navigator.openVoiceOnboarding(VoiceOnboardingOrigin.settings),
          ),
        if (uiState == VoiceProfileUiState.active) ...[
          AlloButton(
            label: 'Refaire mon enregistrement',
            variant: AlloButtonVariant.outline,
            glyph: AlloGlyph.restart,
            onPressed: settings.deletingVoice
                ? null
                : navigator.openVoiceProfileManagement,
          ),
          const SizedBox(height: AlloSpace.sm),
          AlloButton(
            label: 'Supprimer mon profil vocal',
            variant: AlloButtonVariant.danger,
            glyph: AlloGlyph.trash,
            loading: settings.deletingVoice,
            onPressed: () => _confirmDelete(context, ref),
          ),
        ],
        if (settings.voiceFailure != null) ...[
          const SizedBox(height: AlloSpace.md),
          NoticeBanner(
            message: '${settings.voiceFailure!.message} Votre profil vocal '
                'n’a pas été modifié.',
            isError: true,
          ),
        ],
        if (settings.voiceNotice != null) ...[
          const SizedBox(height: AlloSpace.md),
          NoticeBanner(message: settings.voiceNotice!),
        ],
      ],
    );
  }
}
