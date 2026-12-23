import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/presence.dart';

int _rank(PresenceState state) => switch (state) {
      PresenceState.online => 0,
      PresenceState.offline => 1,
      PresenceState.unknown => 2,
    };

/// Contacts en ligne d'abord, puis hors ligne, puis statut inconnu ; ordre
/// alphabétique à l'intérieur de chaque groupe.
List<Contact> sortByPresence(
  List<Contact> contacts,
  PresenceInfo Function(String userId) presenceOf,
) {
  final sorted = List<Contact>.of(contacts);
  sorted.sort((a, b) {
    final byPresence =
        _rank(presenceOf(a.id).state).compareTo(_rank(presenceOf(b.id).state));
    if (byPresence != 0) return byPresence;
    return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  });
  return sorted;
}
