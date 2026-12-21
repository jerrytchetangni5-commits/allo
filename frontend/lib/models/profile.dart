class Profile {
  const Profile({
    required this.id,
    required this.username,
    this.nom,
    this.prenom,
    this.telephone,
    required this.langue,
    this.avatarUrl,
    required this.statut,
    this.createdAt,
  });

  final String id;
  final String username;
  final String? nom;
  final String? prenom;
  final String? telephone;
  final String langue;
  final String? avatarUrl;
  final String statut;
  final DateTime? createdAt;

  factory Profile.fromMap(Map<String, dynamic> map) {
    return Profile(
      id: map['id'] as String,
      username: (map['username'] ?? '') as String,
      nom: map['nom'] as String?,
      prenom: map['prenom'] as String?,
      telephone: map['telephone'] as String?,
      langue: (map['langue'] ?? 'fr') as String,
      avatarUrl: map['avatar_url'] as String?,
      statut: (map['statut'] ?? 'hors_ligne') as String,
      createdAt: map['created_at'] == null
          ? null
          : DateTime.tryParse(map['created_at'] as String),
    );
  }

  String get displayName {
    final full = [prenom, nom]
        .where((p) => p != null && p.trim().isNotEmpty)
        .join(' ')
        .trim();
    return full.isNotEmpty ? full : username;
  }
}
