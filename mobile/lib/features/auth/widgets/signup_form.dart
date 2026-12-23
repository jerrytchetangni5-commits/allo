import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/validators.dart';
import 'package:allo/features/auth/models/auth_models.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_text_field.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/language_picker.dart';
import 'package:allo/shared/widgets/underline_tabs.dart';

/// Inscription : nom d'affichage, identifiant (facultatif), e-mail ou
/// téléphone, mot de passe confirmé et langue principale (FR, EN ou ES).
/// Le consentement vocal est recueilli ensuite, par le parcours vocal partagé.
class SignUpForm extends ConsumerStatefulWidget {
  const SignUpForm({super.key});

  @override
  ConsumerState<SignUpForm> createState() => _SignUpFormState();
}

class _SignUpFormState extends ConsumerState<SignUpForm> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();

  late Language _language = Language.fromCode(
        ui.PlatformDispatcher.instance.locale.languageCode,
      ) ??
      Language.fr;

  String? _nameError;
  String? _usernameError;
  String? _emailError;
  String? _phoneError;
  String? _passwordError;
  String? _confirmError;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool _validate({required bool byPhone}) {
    setState(() {
      _nameError = Validators.displayName(_name.text);
      _usernameError = Validators.usernameOptional(_username.text);
      _emailError = byPhone ? null : Validators.email(_email.text);
      _phoneError = byPhone ? Validators.phone(_phone.text) : null;
      _passwordError = Validators.password(_password.text);
      _confirmError = Validators.confirmPassword(_confirm.text, _password.text);
    });
    return [
      _nameError,
      _usernameError,
      _emailError,
      _phoneError,
      _passwordError,
      _confirmError,
    ].every((error) => error == null);
  }

  void _submit() {
    final form = ref.read(authFormProvider);
    final byPhone = form.method == AuthMethod.phone;
    if (!_validate(byPhone: byPhone)) return;
    final username = _username.text.trim();
    ref.read(authFormProvider.notifier).signUp(
          SignUpData(
            displayName: _name.text.trim(),
            username: username.isEmpty ? null : username,
            email: byPhone ? null : _email.text.trim(),
            phone: byPhone ? Validators.normalizePhone(_phone.text) : null,
            password: _password.text,
            language: _language,
          ),
        );
  }

  void _clear(String? current, VoidCallback reset) {
    if (current != null) setState(reset);
  }

  @override
  Widget build(BuildContext context) {
    final form = ref.watch(authFormProvider);
    final controller = ref.read(authFormProvider.notifier);
    final byPhone = form.method == AuthMethod.phone;
    final enabled = !form.loading;

    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AlloTextField(
            label: 'Nom d’affichage',
            controller: _name,
            errorText: _nameError,
            enabled: enabled,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            onChanged: (_) => _clear(_nameError, () => _nameError = null),
          ),
          const SizedBox(height: AlloSpace.lg),
          AlloTextField(
            label: 'Identifiant (facultatif)',
            controller: _username,
            hint: 'par exemple lea.fontaine',
            errorText: _usernameError,
            enabled: enabled,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newUsername],
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9._]')),
            ],
            onChanged: (_) =>
                _clear(_usernameError, () => _usernameError = null),
          ),
          const SizedBox(height: AlloSpace.lg),
          UnderlineTabs<AuthMethod>(
            semanticLabel: 'S’inscrire avec',
            tabs: const [
              UnderlineTab(value: AuthMethod.email, label: 'E-mail'),
              UnderlineTab(value: AuthMethod.phone, label: 'Téléphone'),
            ],
            selected: form.method,
            onChanged: controller.setMethod,
          ),
          const SizedBox(height: AlloSpace.sm),
          if (byPhone)
            AlloTextField(
              label: 'Numéro de téléphone',
              controller: _phone,
              hint: '+33 6 12 34 56 78',
              errorText: _phoneError,
              enabled: enabled,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.telephoneNumber],
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s().\-]')),
              ],
              onChanged: (_) => _clear(_phoneError, () => _phoneError = null),
            )
          else
            AlloTextField(
              label: 'Adresse e-mail',
              controller: _email,
              hint: 'vous@exemple.com',
              errorText: _emailError,
              enabled: enabled,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              onChanged: (_) => _clear(_emailError, () => _emailError = null),
            ),
          const SizedBox(height: AlloSpace.lg),
          AlloTextField(
            label: 'Mot de passe',
            controller: _password,
            errorText: _passwordError,
            enabled: enabled,
            obscureText: true,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            onChanged: (_) =>
                _clear(_passwordError, () => _passwordError = null),
          ),
          const SizedBox(height: AlloSpace.lg),
          AlloTextField(
            label: 'Confirmer le mot de passe',
            controller: _confirm,
            errorText: _confirmError,
            enabled: enabled,
            obscureText: true,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.newPassword],
            onSubmitted: (_) => _submit(),
            onChanged: (_) => _clear(_confirmError, () => _confirmError = null),
          ),
          const SizedBox(height: AlloSpace.xl),
          LanguagePicker(
            selected: _language,
            enabled: enabled,
            onChanged: (language) => setState(() => _language = language),
          ),
          if (form.failure != null) ...[
            const SizedBox(height: AlloSpace.lg),
            NoticeBanner(message: form.failure!.message, isError: true),
          ],
          const SizedBox(height: AlloSpace.xl),
          AlloButton(
            label: 'Créer mon compte',
            loading: form.loading,
            onPressed: _submit,
          ),
          const SizedBox(height: AlloSpace.sm),
          Text(
            'Après l’inscription, vous serez guidé pour déclarer votre majorité '
            'et donner votre accord à la création de votre profil vocal.',
            style: AlloText.caption.copyWith(color: AlloColors.mist),
          ),
        ],
      ),
    );
  }
}
