import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// Écran d'attente pendant le chargement du profil, avec une issue en cas
/// d'erreur (réessayer ou se déconnecter) : l'utilisateur n'est jamais bloqué.
class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).profile;
    return Scaffold(
      body: AlloBackdrop(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AlloSpace.gutter),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Allo', style: AlloText.hero),
                const SizedBox(height: AlloSpace.xl),
                if (profile.hasError) ...[
                  NoticeBanner(
                    message: profile.failure?.message ??
                        'Impossible de charger votre profil.',
                    isError: true,
                  ),
                  const SizedBox(height: AlloSpace.xl),
                  AlloButton(
                    label: 'Réessayer',
                    onPressed: () =>
                        ref.read(profileProvider.notifier).reload(),
                  ),
                  const SizedBox(height: AlloSpace.sm),
                  AlloButton(
                    label: 'Se déconnecter',
                    variant: AlloButtonVariant.quiet,
                    onPressed: () =>
                        ref.read(authSessionProvider.notifier).signOut(),
                  ),
                ] else
                  const SizedBox(
                    width: 120,
                    child: ThreadProgress(semanticLabel: 'Chargement de votre profil'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
