import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';

/// Session ouverte : identité minimale de l'utilisateur connecté.
@immutable
class AuthSession {
  const AuthSession({required this.userId, this.email, this.phone});

  final String userId;
  final String? email;
  final String? phone;
}

/// Données saisies à l'inscription.
@immutable
class SignUpData {
  const SignUpData({
    required this.displayName,
    required this.password,
    required this.language,
    this.username,
    this.email,
    this.phone,
  });

  final String displayName;
  final String password;
  final Language language;
  final String? username;
  final String? email;
  final String? phone;

  bool get usesPhone => (phone ?? '').isNotEmpty;
}

/// Résultat d'une inscription : selon la configuration Supabase, le compte
/// est ouvert tout de suite, ou il faut d'abord confirmer par SMS ou e-mail.
@immutable
sealed class SignUpOutcome {
  const SignUpOutcome();
}

final class SignedUp extends SignUpOutcome {
  const SignedUp(this.session);

  final AuthSession session;
}

/// Un code SMS à 6 chiffres doit être saisi pour confirmer le numéro.
final class OtpRequired extends SignUpOutcome {
  const OtpRequired(this.phone);

  final String phone;
}

/// Un e-mail de confirmation a été envoyé : le compte s'ouvrira après le clic.
final class EmailConfirmationRequired extends SignUpOutcome {
  const EmailConfirmationRequired(this.email);

  final String email;
}
