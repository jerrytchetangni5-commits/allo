import 'dart:math' as math;

import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/presence_service.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/presence.dart';

/// Réponse automatique d'un contact fictif (démonstration).
class DemoReply {
  const DemoReply({required this.text, required this.language, this.translation});

  final String text;
  final Language language;

  /// Traduction en français, quand la langue du contact n'est pas le français.
  final String? translation;
}

/// Données fictives du module Social & Chat. Les contacts partagent leurs
/// identifiants avec ceux du module Voix & Appels (`DemoData.callers`), pour
/// qu'un appel simulé retrouve le bon contact. Aucune de ces personnes
/// n'existe ; les numéros sont fictifs.
abstract final class DemoSocialData {
  static const String meId = 'demo-me';
  static const String demoEmail = 'lea.fontaine@demo.allo';
  static const String demoPassword = 'demo-allo-2026';
  static const String demoPhone = '+33639980001';
  static const String demoOtp = '123456';

  static const List<Contact> contacts = [
    Contact(
      id: 'demo-mateo',
      displayName: 'Mateo Alvarez',
      language: Language.es,
      username: 'mateo.alvarez',
      phone: '+34600000101',
    ),
    Contact(
      id: 'demo-hannah',
      displayName: 'Hannah Brooks',
      language: Language.en,
      username: 'hannahb',
      phone: '+15550100134',
    ),
    Contact(
      id: 'demo-lucia',
      displayName: 'Lucía Ferrer',
      language: Language.es,
      username: 'lucia.f',
      phone: '+34600000102',
    ),
    Contact(
      id: 'demo-camille',
      displayName: 'Camille Durand',
      language: Language.fr,
      username: 'camille',
      phone: '+33639980002',
    ),
    Contact(
      id: 'demo-noah',
      displayName: 'Noah Fischer',
      language: Language.en,
      username: 'noah.f',
      phone: '+15550100177',
    ),
    Contact(
      id: 'demo-ines',
      displayName: 'Inès Marchand',
      language: Language.fr,
      username: 'ines.m',
      phone: '+33639980003',
    ),
    Contact(
      id: 'demo-diego',
      displayName: 'Diego Ramos',
      language: Language.es,
      username: 'diego.r',
      phone: '+34600000103',
    ),
  ];

  /// Contacts « en ligne » au démarrage de la démonstration.
  static const Set<String> onlineAtStart = {
    'demo-mateo',
    'demo-hannah',
    'demo-camille',
  };

  /// Statuts fictifs, tous marqués `simulated`.
  static Map<String, PresenceInfo> initialPresence(DateTime now) => {
        'demo-mateo': const PresenceInfo(PresenceState.online, simulated: true),
        'demo-hannah':
            const PresenceInfo(PresenceState.online, simulated: true),
        'demo-lucia': PresenceInfo(
          PresenceState.offline,
          lastSeen: now.subtract(const Duration(minutes: 25)),
          simulated: true,
        ),
        'demo-camille':
            const PresenceInfo(PresenceState.online, simulated: true),
        'demo-noah': PresenceInfo(
          PresenceState.offline,
          lastSeen: now.subtract(const Duration(hours: 2)),
          simulated: true,
        ),
        'demo-ines': const PresenceInfo(PresenceState.unknown, simulated: true),
        'demo-diego': PresenceInfo(
          PresenceState.offline,
          lastSeen: now.subtract(const Duration(days: 1)),
          simulated: true,
        ),
      };

  /// Lucía se connecte au bout de 30 s : on voit la présence évoluer.
  static const List<PresenceFlip> flips = [
    PresenceFlip(
      Duration(seconds: 30),
      'demo-lucia',
      PresenceInfo(PresenceState.online, simulated: true),
    ),
  ];

  static const Map<String, List<DemoReply>> replies = {
    'demo-mateo': [
      DemoReply(
        text: 'Perfecto, nos vemos entonces. ¡Gracias, Léa!',
        language: Language.es,
        translation: 'Parfait, on se voit alors. Merci, Léa !',
      ),
      DemoReply(
        text: 'Te mando la carpeta esta tarde.',
        language: Language.es,
        translation: 'Je t’envoie le dossier cet après-midi.',
      ),
    ],
    'demo-hannah': [
      DemoReply(
        text: 'Great, talk soon!',
        language: Language.en,
        translation: 'Super, à bientôt !',
      ),
      DemoReply(
        text: 'Let me know if you need anything else.',
        language: Language.en,
        translation: 'Dis-moi si tu as besoin d’autre chose.',
      ),
    ],
    'demo-camille': [
      DemoReply(text: 'Top, à tout à l’heure !', language: Language.fr),
      DemoReply(text: 'N’oublie pas ton capodastre', language: Language.fr),
    ],
    'demo-lucia': [
      DemoReply(
        text: 'Perfecto, hablamos mañana.',
        language: Language.es,
        translation: 'Parfait, on se parle demain.',
      ),
    ],
    'demo-noah': [
      DemoReply(
        text: 'Sounds good to me.',
        language: Language.en,
        translation: 'Ça me va très bien.',
      ),
    ],
    'demo-ines': [
      DemoReply(text: 'Merci, je regarde ça ce soir.', language: Language.fr),
    ],
    'demo-diego': [
      DemoReply(
        text: 'Vale, gracias por avisarme.',
        language: Language.es,
        translation: 'D’accord, merci de me prévenir.',
      ),
    ],
  };

  /// Pics déterministes d'allure « parole » (pauses comprises). Ils sont
  /// FICTIFS : les notes de démonstration n'ont pas de vrai fichier audio.
  static List<double> peaks(int seed, {int count = 56}) {
    final random = math.Random(seed);
    final out = <double>[];
    for (var i = 0; i < count; i++) {
      final syllable = 0.5 + 0.5 * math.sin(i * 0.9 + seed);
      final envelope = 0.55 + 0.45 * math.sin(i * 0.23 + seed * 0.7);
      var value = (0.15 + 0.85 * syllable * envelope) *
          (0.75 + random.nextDouble() * 0.25);
      if (math.sin(i * 0.31 + seed) > 0.9) value *= 0.06;
      out.add(value.clamp(0.0, 1.0).toDouble());
    }
    return out;
  }
}
