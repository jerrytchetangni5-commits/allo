import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

enum FailureKind {
  network,
  unauthorized,
  invalidCredentials,
  userExists,
  weakPassword,
  otpInvalid,
  emailNotConfirmed,
  notConfigured,
  contractPending,
  permissionDenied,
  notFound,
  server,
  validation,
  unknown,
}

/// Échec métier ou technique, avec un message déjà prêt à afficher en français.
/// Les repositories convertissent toute exception en [AppFailure] : les widgets
/// ne manipulent jamais d'exception brute.
class AppFailure implements Exception {
  const AppFailure(this.kind, this.message, {this.cause, this.statusCode});

  final FailureKind kind;
  final String message;
  final Object? cause;
  final int? statusCode;

  factory AppFailure.network([Object? cause]) => AppFailure(
        FailureKind.network,
        'Connexion impossible. Vérifiez votre réseau, puis réessayez.',
        cause: cause,
      );

  factory AppFailure.unauthorized() => const AppFailure(
        FailureKind.unauthorized,
        'Votre session a expiré. Reconnectez-vous pour continuer.',
      );

  factory AppFailure.notConfigured(String what) => AppFailure(
        FailureKind.notConfigured,
        '$what n’est pas configuré dans cette version de l’application.',
      );

  factory AppFailure.contractPending(String what) => AppFailure(
        FailureKind.contractPending,
        '$what : le contrat avec le backend n’est pas encore validé, '
        'cette fonction n’est pas disponible.',
      );

  factory AppFailure.unknown([Object? cause]) => AppFailure(
        FailureKind.unknown,
        'Une erreur inattendue est survenue. Réessayez dans un instant.',
        cause: cause,
      );

  /// Échec d'une réponse HTTP du relais, d'après son code d'état.
  factory AppFailure.fromStatus(int status) {
    if (status == 401) return AppFailure.unauthorized();
    if (status == 403) {
      return AppFailure(
        FailureKind.permissionDenied,
        'Vous n’avez pas l’autorisation d’effectuer cette action.',
        statusCode: status,
      );
    }
    if (status == 404) {
      return AppFailure(
        FailureKind.notFound,
        'Élément introuvable côté serveur.',
        statusCode: status,
      );
    }
    if (status >= 500) {
      return AppFailure(
        FailureKind.server,
        'Le serveur rencontre un problème. Réessayez dans quelques instants.',
        statusCode: status,
      );
    }
    return AppFailure(
      FailureKind.unknown,
      'La demande a été refusée par le serveur (code $status).',
      statusCode: status,
    );
  }

  /// Convertit n'importe quelle exception en [AppFailure].
  static AppFailure from(Object error) {
    if (error is AppFailure) return error;
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException) {
      return AppFailure.network(error);
    }
    return AppFailure.unknown(error);
  }

  @override
  String toString() => 'AppFailure($kind): $message';
}
