import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/validators.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/features/settings/providers/settings_controller.dart';
import 'package:allo/features/settings/widgets/profile_header.dart';
import 'package:allo/features/settings/widgets/voice_profile_section.dart';
import 'package:allo/shared/models/user_profile.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_dialog.dart';
import 'package:allo/shared/widgets/allo_snack.dart';
import 'package:allo/shared/widgets/allo_text_field.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/demo_badge.dart';
import 'package:allo/shared/widgets/language_picker.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// Onglet 4 : profil, langue principale, profil vocal, déconnexion.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _editName(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final name = await showDialog<String>(
      context: context,
      barrierColor: AlloColors.ink.fade(0.72),
      builder: (_) => _EditNameDialog(initial: profile.displayName),
    );
    if (name == null || name == profile.displayName) return;
    try {
      await ref.read(profileProvider.notifier).updateDisplayName(name);
    } catch (error) {
      if (context.mounted) {
        showAlloSnack(
          context,
          '${AppFailure.from(error).message} Votre nom n’a pas été modifié.',
        );
      }
    }
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAlloConfirm(
      context,
      title: 'Se déconnecter ?',
      body: 'Vous devrez saisir à nouveau vos identifiants pour retrouver '
          'vos conversations sur cet appareil.',
      confirmLabel: 'Se déconnecter',
    );
    if (confirmed) {
      await ref.read(settingsControllerProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileState = ref.watch(profileProvider);
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final profile = profileState.value;

    if (profile == null) {
      return profileState.profile.hasError
          ? ErrorState(
              title: 'Profil indisponible',
              failure: profileState.profile.failure!,
              onRetry: ref.read(profileProvider.notifier).reload,
            )
          : const LoadingState(label: 'Chargement du profil…');
    }

    Widget section(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(top: AlloSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: AlloText.sectionTitle.copyWith(color: AlloColors.mist),
                ),
              ),
              const SizedBox(height: AlloSpace.md),
              child,
              const SizedBox(height: AlloSpace.xl),
              const Divider(),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AlloSpace.gutter,
        AlloSpace.lg,
        AlloSpace.gutter,
        AlloSpace.xxl,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text('Paramètres', style: AlloText.display),
              ),
            ),
            const DemoBadge(),
          ],
        ),
        const SizedBox(height: AlloSpace.xl),
        ProfileHeader(
          profile: profile,
          onEditName: () => _editName(context, ref, profile),
        ),
        const SizedBox(height: AlloSpace.xl),
        const Divider(),
        section(
          'Langue principale',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Les messages et les appels que vous recevez sont traduits '
                'vers cette langue.',
                style: AlloText.body.copyWith(color: AlloColors.stone),
              ),
              const SizedBox(height: AlloSpace.md),
              LanguagePicker(
                label: null,
                selected: profile.language,
                enabled: !settings.savingLanguage,
                onChanged: controller.changeLanguage,
              ),
              if (settings.savingLanguage) ...[
                const SizedBox(height: AlloSpace.md),
                const SizedBox(
                  width: 160,
                  child: ThreadProgress(semanticLabel: 'Enregistrement de la langue'),
                ),
              ],
              if (settings.languageFailure != null) ...[
                const SizedBox(height: AlloSpace.md),
                NoticeBanner(
                  message: '${settings.languageFailure!.message} Votre langue '
                      'n’a pas été modifiée.',
                  isError: true,
                ),
              ],
            ],
          ),
        ),
        section('Profil vocal', const VoiceProfileSection()),
        if (AlloConfig.isDemo)
          section(
            'Démonstration',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Simulez l’arrivée d’un appel pour essayer le module Voix & '
                  'Appels. Les appelants et les voix sont fictifs.',
                  style: AlloText.body.copyWith(color: AlloColors.stone),
                ),
                const SizedBox(height: AlloSpace.md),
                AlloButton(
                  label: 'Simuler un appel entrant',
                  variant: AlloButtonVariant.outline,
                  onPressed: () => context.push(AlloRoutes.demoCalls),
                ),
              ],
            ),
          ),
        section(
          'Compte',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (profile.contactLine.isNotEmpty)
                Text(profile.contactLine, style: AlloText.bodyLarge),
              const SizedBox(height: AlloSpace.md),
              AlloButton(
                label: 'Se déconnecter',
                variant: AlloButtonVariant.outline,
                glyph: null,
                loading: settings.signingOut,
                onPressed: () => _confirmSignOut(context, ref),
              ),
              if (settings.signOutFailure != null) ...[
                const SizedBox(height: AlloSpace.md),
                NoticeBanner(
                  message: settings.signOutFailure!.message,
                  isError: true,
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: AlloSpace.lg),
          child: Text(
            AlloConfig.isDemo
                ? 'Allo 0.2.0 · mode démonstration : données fictives, aucun serveur contacté.'
                : 'Allo 0.2.0 · ${AlloConfig.hasRelayApi ? 'serveur relais configuré' : 'serveur relais non configuré'}.',
            style: AlloText.caption.copyWith(color: AlloColors.mist),
          ),
        ),
      ],
    );
  }
}

class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({required this.initial});

  final String initial;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final error = Validators.displayName(_controller.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AlloColors.charcoal,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AlloSpace.xl),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AlloRadius.md),
        side: const BorderSide(color: AlloColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AlloSpace.xl),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Modifier le nom', style: AlloText.title),
              const SizedBox(height: AlloSpace.lg),
              AlloTextField(
                label: 'Nom d’affichage',
                controller: _controller,
                errorText: _error,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: AlloSpace.xl),
              AlloButton(label: 'Enregistrer', onPressed: _save),
              const SizedBox(height: AlloSpace.sm),
              AlloButton(
                label: 'Annuler',
                variant: AlloButtonVariant.quiet,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
