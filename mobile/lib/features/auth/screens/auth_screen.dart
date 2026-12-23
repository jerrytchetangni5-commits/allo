import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/auth/widgets/login_form.dart';
import 'package:allo/features/auth/widgets/otp_step.dart';
import 'package:allo/features/auth/widgets/signup_form.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/underline_tabs.dart';

/// Bienvenue, connexion et inscription : un seul écran, une bascule animée.
/// La navigation vers l'application est décidée par le routeur dès qu'une
/// session s'ouvre (aucun écran ne navigue lui-même).
class AuthScreen extends ConsumerWidget {
  const AuthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(authFormProvider);
    final controller = ref.read(authFormProvider.notifier);

    final Widget body = form.inOtpStep
        ? const OtpStep()
        : (form.mode == AuthMode.login ? const LoginForm() : const SignUpForm());

    return Scaffold(
      body: AlloBackdrop(
        child: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(
              AlloSpace.gutter,
              AlloSpace.xl,
              AlloSpace.gutter,
              AlloSpace.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text('Allo', style: AlloText.hero),
                ),
                const SizedBox(height: AlloSpace.sm),
                Text(
                  'Écrivez, parlez. Chacun dans sa langue, avec sa propre voix.',
                  style: AlloText.bodyLarge.copyWith(color: AlloColors.stone),
                ),
                const SizedBox(height: AlloSpace.xxl),
                if (!form.inOtpStep) ...[
                  UnderlineTabs<AuthMode>(
                    semanticLabel: 'Connexion ou inscription',
                    tabs: const [
                      UnderlineTab(value: AuthMode.login, label: 'Connexion'),
                      UnderlineTab(value: AuthMode.signUp, label: 'Inscription'),
                    ],
                    selected: form.mode,
                    onChanged: controller.setMode,
                  ),
                  const SizedBox(height: AlloSpace.xl),
                ],
                if (form.notice != null) ...[
                  NoticeBanner(message: form.notice!),
                  const SizedBox(height: AlloSpace.lg),
                ],
                AnimatedSwitcher(
                  duration: context.motion(AlloMotion.base),
                  switchInCurve: AlloMotion.emphasized,
                  switchOutCurve: AlloMotion.exit,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: animation.drive(
                        Tween<Offset>(
                          begin: const Offset(0, 0.03),
                          end: Offset.zero,
                        ),
                      ),
                      child: child,
                    ),
                  ),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, if (current != null) current],
                  ),
                  child: KeyedSubtree(
                    key: ValueKey<String>('${form.mode.name}-${form.inOtpStep}'),
                    child: body,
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
