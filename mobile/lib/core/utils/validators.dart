import 'package:allo/core/config/allo_config.dart';

/// Validation des champs de formulaire. Chaque méthode renvoie un message en
/// français, ou null si la valeur est valide.
abstract final class Validators {
  static final RegExp _email =
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');
  static final RegExp _phone = RegExp(r'^\+[1-9]\d{7,14}$');
  static final RegExp _username = RegExp(r'^[a-zA-Z0-9._]{3,20}$');
  static final RegExp _otp = RegExp(r'^\d{6}$');

  /// Retire espaces, points, tirets et parenthèses d'un numéro saisi.
  static String normalizePhone(String raw) =>
      raw.replaceAll(RegExp(r'[\s.\-()]'), '');

  static String? email(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Saisissez votre adresse e-mail.';
    if (!_email.hasMatch(v)) return 'Cette adresse e-mail n’est pas valide.';
    return null;
  }

  static String? phone(String? value) {
    final v = normalizePhone(value ?? '');
    if (v.isEmpty) return 'Saisissez votre numéro de téléphone.';
    if (!_phone.hasMatch(v)) {
      return 'Utilisez le format international, par exemple +33612345678.';
    }
    return null;
  }

  static String? password(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Saisissez votre mot de passe.';
    if (v.length < AlloConfig.minPasswordLength) {
      return 'Au moins ${AlloConfig.minPasswordLength} caractères.';
    }
    return null;
  }

  /// Pour la connexion : seul le caractère obligatoire compte (le serveur juge).
  static String? passwordPresent(String? value) =>
      (value ?? '').isEmpty ? 'Saisissez votre mot de passe.' : null;

  static String? confirmPassword(String? value, String original) {
    if ((value ?? '').isEmpty) return 'Confirmez votre mot de passe.';
    if (value != original) return 'Les deux mots de passe sont différents.';
    return null;
  }

  static String? displayName(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Saisissez votre nom d’affichage.';
    if (v.length < 2) return 'Au moins 2 caractères.';
    if (v.length > 40) return 'Au plus 40 caractères.';
    return null;
  }

  /// Identifiant utilisateur : facultatif, mais valide s'il est renseigné.
  static String? usernameOptional(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (!_username.hasMatch(v)) {
      return '3 à 20 caractères : lettres, chiffres, point ou tiret bas.';
    }
    return null;
  }

  static String? otp(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Saisissez le code reçu par SMS.';
    if (!_otp.hasMatch(v)) return 'Le code comporte 6 chiffres.';
    return null;
  }
}
