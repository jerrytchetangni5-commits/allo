/// Recherche locale insensible à la casse et aux accents.

const Map<String, String> _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
  'ç': 'c',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
  'ñ': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
  'ý': 'y', 'ÿ': 'y',
};

/// Minuscules, sans accents.
String foldForSearch(String input) {
  final buffer = StringBuffer();
  for (final rune in input.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_accents[char] ?? char);
  }
  return buffer.toString();
}

String _digits(String input) => input.replaceAll(RegExp(r'\D'), '');

/// Vrai si [query] correspond à l'un des [fields] (nom, identifiant, numéro).
/// Une requête d'au moins 3 chiffres est aussi comparée aux chiffres des numéros.
bool matchesQuery(String query, Iterable<String?> fields) {
  final q = foldForSearch(query).trim();
  if (q.isEmpty) return true;
  final queryDigits = _digits(q);
  for (final field in fields) {
    if (field == null || field.isEmpty) continue;
    if (foldForSearch(field).contains(q)) return true;
    if (queryDigits.length >= 3 && _digits(field).contains(queryDigits)) {
      return true;
    }
  }
  return false;
}
