import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/onboarding/providers/onboarding_controller.dart';
import 'package:allo/features/onboarding/widgets/consent_step.dart';
import 'package:allo/features/onboarding/widgets/preview_step.dart';
import 'package:allo/features/onboarding/widgets/recording_step.dart';
import 'package:allo/features/onboarding/widgets/step_progress.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Onboarding vocal en trois étapes, avec transitions directionnelles.
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<bool>(
      onboardingProvider.select((s) => s.completed),
      (previous, completed) {
        if (completed) context.go(AlloRoutes.home);
      },
    );

    final step = ref.watch(onboardingProvider.select((s) => s.step));
    final forward = ref.watch(onboardingProvider.select((s) => s.forward));
    final controller = ref.read(onboardingProvider.notifier);

    return PopScope(
      canPop: step == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) controller.back();
      },
      child: Scaffold(
        body: AlloBackdrop(
          child: SafeArea(
            child: Column(
              children: [
                _Header(step: step, onBack: controller.back),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: context.motion(AlloMotion.slow),
                    switchInCurve: AlloMotion.emphasized,
                    switchOutCurve: AlloMotion.exit,
                    transitionBuilder: (child, animation) {
                      final incoming = child.key == ValueKey<int>(step);
                      final direction = (forward ? 1.0 : -1.0) * (incoming ? 1.0 : -1.0);
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: animation.drive(
                            Tween<Offset>(
                              begin: Offset(0.06 * direction, 0),
                              end: Offset.zero,
                            ),
                          ),
                          child: child,
                        ),
                      );
                    },
                    child: KeyedSubtree(
                      key: ValueKey<int>(step),
                      child: switch (step) {
                        0 => const ConsentStep(),
                        1 => const RecordingStep(),
                        _ => const PreviewStep(),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.step, required this.onBack});

  final int step;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AlloSpace.gutter,
        AlloSpace.sm,
        AlloSpace.gutter,
        0,
      ),
      child: Column(
        children: [
          SizedBox(
            height: AlloSpace.touch,
            child: Row(
              children: [
                if (step > 0)
                  Pressable(
                    onPressed: onBack,
                    semanticLabel: 'Retour à l’étape précédente',
                    focusRadius: AlloRadius.sm,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const AlloIcon(AlloGlyph.back, size: 20),
                        const SizedBox(width: AlloSpace.xs),
                        Text(
                          'Retour',
                          style: AlloText.label.copyWith(color: AlloColors.stone),
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                ExcludeSemantics(
                  child: Text(
                    'Étape ${step + 1} sur 3',
                    style: AlloText.label.copyWith(color: AlloColors.mist),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AlloSpace.sm),
          StepProgress(step: step),
        ],
      ),
    );
  }
}
