import 'profile.dart';

class Contact {
  const Contact({
    required this.id,
    required this.contactUserId,
    required this.statut,
    required this.profile,
  });

  final String id;
  final String contactUserId;
  final String statut;
  final Profile profile;

  bool get isAccepted => statut == 'accepte';
}
