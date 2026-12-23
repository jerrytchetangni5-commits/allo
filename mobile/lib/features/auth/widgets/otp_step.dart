import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/validators.dart';
import 'package:allo/data/demo/demo_social_data.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_text_field.dart';
import 'package:allo/shared/widgets/async_states.dart';

/// Saisie du code à 6 chiffres reçu par SMS (connexion ou confirmation d'inscription).
class OtpStep extends ConsumerStatefulWidget {
  const OtpStep({super.key});

  @override
  ConsumerState<OtpStep> createState() => _OtpStepState();
}

class _OtpStepState extends ConsumerState<OtpStep> {
  static const int _cooldownSeconds = 30;

  final TextEditingController _code = TextEditingController();
  Timer? _timer;
  int _cooldown = _cooldownSeconds;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = _cooldownSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_cooldown <= 1) {
        timer.cancel();
        setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown -= 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final error = Validators.otp(_code.text);
    setState(() => _error = error);
    if (error != null) return;
    ref.read(authFormProvider.notifier).verifyOtp(_code.text.trim());
  }

  Future<void> _resend() async {
    await ref.read(authFormProvider.notifier).resendOtp();
    if (mounted) _startCooldown();
  }

  @override
  Widget build(BuildContext context) {
    final form = ref.watch(authFormProvider);
    final controller = ref.read(authFormProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Saisissez le code', style: AlloText.title),
        const SizedBox(height: AlloSpace.sm),
        Text(
          'Un code à 6 chiffres a été envoyé au ${form.otpPhone}.',
          style: AlloText.body.copyWith(color: AlloColors.stone),
        ),
        const SizedBox(height: AlloSpace.xl),
        AlloTextField(
          label: 'Code reçu par SMS',
          controller: _code,
          hint: '123456',
          errorText: _error,
          enabled: !form.loading,
          autofocus: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.oneTimeCode],
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (_) => _submit(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        if (form.failure != null) ...[
          const SizedBox(height: AlloSpace.lg),
          NoticeBanner(message: form.failure!.message, isError: true),
        ],
        const SizedBox(height: AlloSpace.xl),
        AlloButton(label: 'Valider', loading: form.loading, onPressed: _submit),
        if (!form.otpIsSignUp) ...[
          const SizedBox(height: AlloSpace.sm),
          AlloButton(
            label: _cooldown > 0
                ? 'Renvoyer le code dans $_cooldown s'
                : 'Renvoyer le code',
            variant: AlloButtonVariant.quiet,
            onPressed: (_cooldown > 0 || form.loading) ? null : _resend,
          ),
        ],
        AlloButton(
          label: form.otpIsSignUp ? 'Revenir au formulaire' : 'Modifier le numéro',
          variant: AlloButtonVariant.quiet,
          onPressed: form.loading ? null : controller.backFromOtp,
        ),
        if (AlloConfig.isDemo) ...[
          const SizedBox(height: AlloSpace.xs),
          Text(
            'Mode démonstration : le code est ${DemoSocialData.demoOtp}.',
            style: AlloText.caption.copyWith(color: AlloColors.mist),
          ),
        ],
      ],
    );
  }
}
