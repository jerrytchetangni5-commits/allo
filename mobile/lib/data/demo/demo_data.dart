import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/features/onboarding/models/onboarding_models.dart';

/// Données fictives du mode démonstration. Aucune ne représente une vraie
/// personne ni un vrai numéro.
abstract final class DemoData {
  static const String userName = 'Léa Fontaine';

  static const List<IncomingCall> callers = [
    IncomingCall(
      id: 'demo-call-mateo',
      caller: CallParty(
        id: 'demo-mateo',
        name: 'Mateo Alvarez',
        subtitle: 'Madrid, Espagne',
        language: Language.es,
      ),
      targetLanguage: Language.fr,
    ),
    IncomingCall(
      id: 'demo-call-hannah',
      caller: CallParty(
        id: 'demo-hannah',
        name: 'Hannah Brooks',
        subtitle: 'Austin, États-Unis',
        language: Language.en,
      ),
      targetLanguage: Language.fr,
    ),
    IncomingCall(
      id: 'demo-call-lucia',
      caller: CallParty(
        id: 'demo-lucia',
        name: 'Lucía Ferrer',
        subtitle: 'Valence, Espagne',
        language: Language.es,
      ),
      targetLanguage: Language.fr,
      translationReady: false,
    ),
  ];

  /// Texte guidé de l'enregistrement : phrases courtes, sons variés, chiffres.
  static const List<ReadingLine> readingScript = [
    ReadingLine(
      'Chaque matin, j\'ouvre la fenêtre et j\'écoute la ville se réveiller.',
      4.0,
    ),
    ReadingLine(
      'Le café est encore chaud, et la journée n\'a pas encore de visage.',
      4.0,
    ),
    ReadingLine(
      'Je parle à mon rythme, sans me presser, comme à un ami de longue date.',
      4.5,
    ),
    ReadingLine(
      'Quelques chiffres pour finir : douze, quarante-sept, trois cent quatre-vingt-neuf.',
      4.5,
    ),
    ReadingLine(
      'Où que vous soyez, j\'aimerais que ma voix vous parvienne telle qu\'elle est.',
      4.0,
    ),
    ReadingLine(
      'Merci d\'avoir pris le temps de m\'écouter jusqu\'au bout.',
      3.0,
    ),
  ];

  static Duration get readingDuration => Duration(
        milliseconds: (readingScript.fold<double>(
                  0,
                  (total, line) => total + line.seconds,
                ) *
                1000)
            .round(),
      );
}
