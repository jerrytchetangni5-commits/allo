import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/errors/app_failure.dart';

/// Unique endroit où les erreurs Supabase deviennent des [AppFailure].
/// Les messages d'erreur d'authentification sont reconnus par leur texte :
/// à ajuster si la configuration Supabase change.
AppFailure mapSupabaseError(Object error) {
  if (error is AppFailure) return error;

  if (error is sb.AuthException) {
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return const AppFailure(
        FailureKind.invalidCredentials,
        'E-mail ou mot de passe incorrect.',
      );
    }
    if (message.contains('email not confirmed')) {
      return const AppFailure(
        FailureKind.emailNotConfirmed,
        'Confirmez d’abord votre adresse e-mail (lien reçu par courriel).',
      );
    }
    if (message.contains('already registered') ||
        message.contains('already been registered')) {
      return const AppFailure(
        FailureKind.userExists,
        'Un compte existe déjà avec ces informations.',
      );
    }
    if (message.contains('password') &&
        (message.contains('at least') || message.contains('weak'))) {
      return const AppFailure(
        FailureKind.weakPassword,
        'Ce mot de passe est trop faible. Choisissez-en un plus long.',
      );
    }
    if (message.contains('otp') ||
        (message.contains('token') &&
            (message.contains('expired') || message.contains('invalid')))) {
      return const AppFailure(
        FailureKind.otpInvalid,
        'Code incorrect ou expiré. Vérifiez le SMS reçu.',
      );
    }
    if (message.contains('rate limit') || message.contains('too many')) {
      return const AppFailure(
        FailureKind.unknown,
        'Trop de tentatives. Patientez un instant avant de réessayer.',
      );
    }
    return AppFailure(
      FailureKind.unknown,
      'L’authentification a échoué. Réessayez.',
      cause: error,
    );
  }

  if (error is sb.PostgrestException) {
    if (error.code == '42501') {
      return const AppFailure(
        FailureKind.permissionDenied,
        'Vous n’avez pas l’autorisation d’accéder à ces données.',
      );
    }
    if (error.code == 'PGRST116') {
      return const AppFailure(FailureKind.notFound, 'Élément introuvable.');
    }
    return AppFailure(
      FailureKind.server,
      'Le serveur de données a refusé la requête.',
      cause: error,
    );
  }

  return AppFailure.from(error);
}
