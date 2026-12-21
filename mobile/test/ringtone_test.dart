import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/services/ringtone_service.dart';

/// La sonnerie est générée : on vérifie donc sa structure (en-tête WAV valide) et
/// son motif (du son pendant les impulsions, du silence entre elles). Sans cela,
/// l'écran d'appel entrant ne produisait qu'une vibration.
void main() {
  group('sonnerie générée', () {
    late Uint8List wav;

    setUpAll(() => wav = ringtoneWav());

    test('en-tête WAV valide', () {
      String texte(int debut, int longueur) =>
          String.fromCharCodes(wav.sublist(debut, debut + longueur));

      expect(texte(0, 4), 'RIFF');
      expect(texte(8, 4), 'WAVE');
      expect(texte(12, 4), 'fmt ');
      expect(texte(36, 4), 'data');

      final entete = ByteData.sublistView(wav);
      expect(entete.getUint16(20, Endian.little), 1, reason: 'PCM');
      expect(entete.getUint16(22, Endian.little), 1, reason: 'monocanal');
      expect(entete.getUint16(34, Endian.little), 16, reason: '16 bits');
      // La taille annoncée dans data doit correspondre au reste du fichier.
      expect(entete.getUint32(40, Endian.little), wav.length - 44);
    });

    test('durée du motif : 3 secondes', () {
      final entete = ByteData.sublistView(wav);
      final frequence = entete.getUint32(24, Endian.little);
      final echantillons = (wav.length - 44) ~/ 2;
      expect(echantillons / frequence, closeTo(3.0, 0.05));
    });

    test('du son pendant les impulsions, du silence entre elles', () {
      final donnees = Int16List.sublistView(wav, 44);

      // 0,0 – 0,4 s : première impulsion → du signal
      expect(donnees.sublist(0, 4410).any((v) => v.abs() > 100), isTrue);
      // 0,5 s : entre les deux impulsions → silence
      expect(donnees.sublist(10000, 13000).every((v) => v == 0), isTrue);
      // 0,7 s : seconde impulsion → du signal
      expect(donnees.sublist(15000, 19000).any((v) => v.abs() > 100), isTrue);
      // 2,0 s : longue pause finale → silence
      expect(donnees.sublist(45000, 60000).every((v) => v == 0), isTrue);
    });

    test('le signal reste dans les bornes du 16 bits', () {
      final donnees = Int16List.sublistView(wav, 44);
      expect(donnees.every((v) => v >= -32768 && v <= 32767), isTrue);
      final pic = donnees.map((v) => v.abs()).reduce((a, b) => a > b ? a : b);
      expect(pic, greaterThan(5000), reason: 'la sonnerie doit être audible');
      expect(pic, lessThan(32767), reason: 'sans saturation');
    });
  });
}
