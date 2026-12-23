import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/utils/text_search.dart';

/// Contact de l'utilisateur. La présence (en ligne / hors ligne) n'en fait
/// pas partie : elle vient d'un service temps réel séparé.
@immutable
class Contact {
  const Contact({
    required this.id,
    required this.displayName,
    required this.language,
    this.username,
    this.phone,
    this.avatarUrl,
  });

  final String id;
  final String displayName;
  final Language language;
  final String? username;
  final String? phone;
  final String? avatarUrl;

  /// Recherche locale par nom, identifiant ou numéro.
  bool matches(String query) =>
      matchesQuery(query, [displayName, username, phone]);
}
