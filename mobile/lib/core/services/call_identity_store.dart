import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Ce que l'appareil retient de son utilisateur pour les appels réels :
/// son nom, la langue qu'il parle et l'identifiant de sa voix clonée.
@immutable
class CallIdentity {
  const CallIdentity({this.nom = '', this.langue = 'fr', this.profil = ''});

  final String nom;

  /// Langue parlée par l'utilisateur (fr, en, es).
  final String langue;

  /// Profil vocal cloné créé à l'inscription (vide tant qu'il n'existe pas).
  final String profil;

  bool get isReady => nom.trim().isNotEmpty;

  CallIdentity copyWith({String? nom, String? langue, String? profil}) =>
      CallIdentity(
        nom: nom ?? this.nom,
        langue: langue ?? this.langue,
        profil: profil ?? this.profil,
      );

  Map<String, dynamic> toJson() => {'nom': nom, 'langue': langue, 'profil': profil};

  static CallIdentity fromJson(Map<String, dynamic> json) => CallIdentity(
        nom: (json['nom'] as String?) ?? '',
        langue: (json['langue'] as String?) ?? 'fr',
        profil: (json['profil'] as String?) ?? '',
      );
}

/// Range cette identité dans le dossier de l'application : elle survit aux
/// redémarrages, sans compte ni réseau.
class CallIdentityStore {
  CallIdentityStore();

  Future<File> _fichier() async {
    final dossier = await getApplicationSupportDirectory();
    return File('${dossier.path}/allo_identite.json');
  }

  Future<CallIdentity> read() async {
    try {
      final fichier = await _fichier();
      if (!await fichier.exists()) return const CallIdentity();
      final brut = jsonDecode(await fichier.readAsString());
      if (brut is Map<String, dynamic>) return CallIdentity.fromJson(brut);
    } catch (error) {
      debugPrint('Allo : identité illisible ($error).');
    }
    return const CallIdentity();
  }

  /// Enregistre les champs fournis et rend l'identité complète à jour.
  Future<CallIdentity> merge({
    String? nom,
    String? langue,
    String? profil,
  }) async {
    final actuelle = await read();
    final maj = actuelle.copyWith(nom: nom, langue: langue, profil: profil);
    try {
      final fichier = await _fichier();
      await fichier.writeAsString(jsonEncode(maj.toJson()), flush: true);
    } catch (error) {
      debugPrint('Allo : identité non enregistrée ($error).');
    }
    return maj;
  }
}
