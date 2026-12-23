import 'package:flutter/foundation.dart';

import 'package:allo/shared/models/contact.dart';

/// Relation entre l'utilisateur connecté et un profil de l'annuaire.
enum ContactRelation { none, pendingIn, pendingOut, contact, blocked }

@immutable
class DirectoryUser {
  const DirectoryUser({required this.contact, required this.relation});

  final Contact contact;
  final ContactRelation relation;
}

@immutable
class ContactsDirectory {
  const ContactsDirectory({
    this.accepted = const <Contact>[],
    this.incoming = const <Contact>[],
    this.outgoing = const <Contact>[],
  });

  final List<Contact> accepted;
  final List<Contact> incoming;
  final List<Contact> outgoing;
}

/// Résultat d'une demande d'ajout : acceptée immédiatement si l'autre
/// personne nous avait déjà ajouté, sinon en attente de sa réponse.
enum AddContactOutcome { pending, accepted }
