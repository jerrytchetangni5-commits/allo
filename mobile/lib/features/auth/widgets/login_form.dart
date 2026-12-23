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
import 'package:allo/shared/widgets/underline_tabs.dart';

/// Connexion par e-mail et mot de passe, ou par numéro de téléphone avec un
/// code à usage unique reçu par SMS.
class LoginForm extends ConsumerStatefulWidget {
  const LoginForm({super.key});

  @override
  ConsumerState<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends ConsumerState<LoginForm> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  String? _emailError;
  String? _passwordError;
  String? _phoneError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    final form = ref.read(authFormProvider);
    final controller = ref.read(authFormProvider.notifier);
    if (form.method == AuthMethod.email) {
      final email = Validators.email(_email.text);
      final password = Validators.passwordPresent(_password.text);
      setState(() {
        _emailError = email;
        _passwordError = password;
      });
      if (email != null || password != null) return;
      controller.signInWithEmail(_email.text.trim(), _password.text);
    } else {
      final phone = Validators.phone(_phone.text);
      setState(() => _phoneError = phone);
      if (phone != null) return;
      controller.requestLoginOtp(_phone.text);
    }
  }

  void _fillDemo() {
    setState(() {
      _email.text = DemoSocialData.demoEmail;
      _password.text = DemoSocialData.demoPassword;
      _phone.text = DemoSocialData.demoPhone;
      _emailError = null;
      _passwordError = null;
      _phoneError = null;
    });
    ref.read(authFormProvider.notifier).clearFailure();
  }

  @override
  Widget build(BuildContext context) {
    final form = ref.watch(authFormProvider);
    final controller = ref.read(authFormProvider.notifier);
    final byEmail = form.method == AuthMethod.email;

    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UnderlineTabs<AuthMethod>(
            semanticLabel: 'Méthode de connexion',
            tabs: const [
              UnderlineTab(value: AuthMethod.email, label: 'E-mail'),
              UnderlineTab(value: AuthMethod.phone, label: 'Téléphone'),
            ],
            selected: form.method,
            onChanged: controller.setMethod,
          ),
          const SizedBox(height: AlloSpace.lg),
          if (byEmail) ...[
            AlloTextField(
              label: 'Adresse e-mail',
              controller: _email,
              hint: 'vous@exemple.com',
              errorText: _emailError,
              enabled: !form.loading,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              onChanged: (_) {
                if (_emailError != null) setState(() => _emailError = null);
              },
            ),
            const SizedBox(height: AlloSpace.lg),
            AlloTextField(
              label: 'Mot de passe',
              controller: _password,
              errorText: _passwordError,
              enabled: !form.loading,
              obscureText: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_passwordError != null) {
                  setState(() => _passwordError = null);
                }
              },
            ),
          ] else
            AlloTextField(
              label: 'Numéro de téléphone',
              controller: _phone,
              hint: '+33 6 12 34 56 78',
              errorText: _phoneError,
              enabled: !form.loading,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.telephoneNumber],
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s().\-]')),
              ],
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_phoneError != null) setState(() => _phoneError = null);
              },
            ),
          if (form.failure != null) ...[
            const SizedBox(height: AlloSpace.lg),
            NoticeBanner(message: form.failure!.message, isError: true),
          ],
          const SizedBox(height: AlloSpace.xl),
          AlloButton(
            label: byEmail ? 'Se connecter' : 'Recevoir le code par SMS',
            loading: form.loading,
            onPressed: _submit,
          ),
          if (AlloConfig.isDemo) ...[
            const SizedBox(height: AlloSpace.sm),
            AlloButton(
              label: 'Remplir avec le compte de démonstration',
              variant: AlloButtonVariant.quiet,
              onPressed: form.loading ? null : _fillDemo,
            ),
            const SizedBox(height: AlloSpace.xs),
            Text(
              'Mode démonstration : compte fictif, aucun serveur contacté. '
              'Code SMS de démonstration : ${DemoSocialData.demoOtp}.',
              style: AlloText.caption.copyWith(color: AlloColors.mist),
            ),
          ],
        ],
      ),
    );
  }
}
