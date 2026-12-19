/// Langues prises en charge par le MVP.
enum Language {
  fr(code: 'fr', short: 'FR', nativeName: 'Français', frenchName: 'français'),
  en(code: 'en', short: 'EN', nativeName: 'English', frenchName: 'anglais'),
  es(code: 'es', short: 'ES', nativeName: 'Español', frenchName: 'espagnol');

  const Language({
    required this.code,
    required this.short,
    required this.nativeName,
    required this.frenchName,
  });

  final String code;
  final String short;
  final String nativeName;
  final String frenchName;

  /// Accepte `fr`, `FR`, `fr-FR`, `fr_FR`. Renvoie null si la langue est inconnue.
  static Language? fromCode(String? raw) {
    if (raw == null) return null;
    final base = raw.toLowerCase().split(RegExp('[-_]')).first;
    for (final language in values) {
      if (language.code == base) return language;
    }
    return null;
  }
}
