import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/services/ringtone_service.dart';

/// La sonnerie est fabriquée en mémoire : on vérifie qu'elle est jouable
/// (entête WAV valide, durée du motif, et du son réellement émis) plutôt que
/// de dépendre d'un fichier livré.
void main() {
  test('la sonnerie est un WAV PCM 16 bits monocanal valide', () {
    final octets = ringtoneWav(sampleRate: 16000);
    final data = ByteData.sublistView(octets);

    expect(String.fromCharCodes(octets.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(octets.sublist(8, 12)), 'WAVE');
    expect(data.getUint16(20, Endian.little), 1, reason: 'PCM');
    expect(data.getUint16(22, Endian.little), 1, reason: 'monocanal');
    expect(data.getUint32(24, Endian.little), 16000);
    expect(data.getUint16(34, Endian.little), 16, reason: '16 bits');
    expect(data.getUint32(40, Endian.little), octets.length - 44);
  });

  test('le motif dure 3 secondes et contient deux impulsions', () {
    const frequence = 16000;
    final octets = ringtoneWav(sampleRate: frequence);
    final data = ByteData.sublistView(octets);
    final echantillons = (octets.length - 44) ~/ 2;

    // 0,4 + 0,2 + 0,4 + 2,0 s
    expect(echantillons / frequence, closeTo(3.0, 0.01));

    var sonores = 0;
    for (var i = 0; i < echantillons; i++) {
      if (data.getInt16(44 + i * 2, Endian.little) != 0) sonores++;
    }
    // Environ 0,8 s de son : deux impulsions de 0,4 s.
    expect(sonores / frequence, closeTo(0.8, 0.05));
  });

  test('le silence entre les impulsions n’émet aucun échantillon', () {
    const frequence = 16000;
    final octets = ringtoneWav(sampleRate: frequence);
    final data = ByteData.sublistView(octets);
    // Zone de silence : de 0,45 s à 0,55 s après le début.
    for (var t = 0.45; t < 0.55; t += 0.01) {
      final index = (t * frequence).round();
      expect(data.getInt16(44 + index * 2, Endian.little), 0);
    }
  });
}
