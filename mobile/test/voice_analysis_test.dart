import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/services/voice_analysis.dart';

/// Petit générateur de WAV PCM 16 bits pour tester l'analyse et l'effet.
WavAudio _tone({
  int sampleRate = 16000,
  int channels = 1,
  double seconds = 1.0,
  double amplitude = 8000,
  double frequency = 180,
}) {
  final frames = (sampleRate * seconds).round();
  final pcm = Uint8List(frames * channels * 2);
  final data = ByteData.sublistView(pcm);
  for (var n = 0; n < frames; n++) {
    final value =
        (amplitude * math.sin(2 * math.pi * frequency * n / sampleRate)).round();
    for (var c = 0; c < channels; c++) {
      data.setInt16((n * channels + c) * 2, value, Endian.little);
    }
  }
  return WavAudio(sampleRate: sampleRate, channels: channels, pcm: pcm);
}

void main() {
  group('WAV', () {
    test('encode puis decode retrouve la durée et les échantillons', () {
      final source = _tone(seconds: 2.5, channels: 2);
      final decoded = WavAudio.decode(source.encode());
      expect(decoded.sampleRate, 16000);
      expect(decoded.channels, 2);
      expect(decoded.duration.inMilliseconds, closeTo(2500, 2));
      expect(decoded.pcm.length, source.pcm.length);
    });

    test('un fichier qui n’est pas du WAV est refusé', () {
      expect(
        () => WavAudio.decode(Uint8List.fromList(List<int>.filled(64, 7))),
        throwsFormatException,
      );
    });
  });

  group('effet vocal piloté par le ton', () {
    test('un ton constant ne déforme rien', () {
      final source = _tone();
      final processed = source.applyToneEffect(const VoiceTone(
        expressivity: 0.1,
        voicedRatio: 1,
        meanLevel: 0.4,
      ));
      expect(processed.pcm, source.pcm);
    });

    test('un ton animé modifie le signal sans changer la durée', () {
      final source = _tone();
      final processed = source.applyToneEffect(const VoiceTone(
        expressivity: 0.8,
        voicedRatio: 0.9,
        meanLevel: 0.5,
      ));
      expect(processed.duration, source.duration);
      expect(processed.pcm, isNot(source.pcm));

      final before = ByteData.sublistView(source.pcm);
      final after = ByteData.sublistView(processed.pcm);
      var differs = 0;
      for (var i = 0; i < source.sampleCount; i++) {
        if (before.getInt16(i * 2, Endian.little) !=
            after.getInt16(i * 2, Endian.little)) {
          differs++;
        }
      }
      expect(differs, greaterThan(source.sampleCount ~/ 2));
    });
  });

  group('mesure du ton', () {
    test('des niveaux réguliers donnent un ton constant', () {
      final analyzer = ToneAnalyzer();
      for (var i = 0; i < 200; i++) {
        analyzer.add(0.42);
      }
      final tone = analyzer.build();
      expect(tone.expressivity, lessThan(0.2));
      expect(tone.isFlat, isTrue);
      expect(tone.label, 'ton constant');
    });

    test('des niveaux très variables donnent un ton animé', () {
      final analyzer = ToneAnalyzer();
      final random = math.Random(3);
      for (var i = 0; i < 400; i++) {
        analyzer.add(0.05 + random.nextDouble() * 0.95);
      }
      final tone = analyzer.build();
      expect(tone.expressivity, greaterThan(0.4));
      expect(tone.isFlat, isFalse);
    });
  });

  group('détection de voix', () {
    test('le silence ne fait pas avancer le texte', () {
      final gate = VoiceGate();
      for (var i = 0; i < 50; i++) {
        gate.feed(0.01, const Duration(milliseconds: 80));
      }
      expect(gate.voiced, Duration.zero);
    });

    test('la parole fait avancer le texte, avec une courte mémoire', () {
      final gate = VoiceGate(hold: const Duration(milliseconds: 200));
      const step = Duration(milliseconds: 100);
      for (var i = 0; i < 10; i++) {
        gate.feed(0.5, step);
      }
      expect(gate.voiced, const Duration(seconds: 1));
      // Une respiration garde le texte vivant un instant…
      gate.feed(0.0, step);
      gate.feed(0.0, step);
      expect(gate.voiced, const Duration(milliseconds: 1200));
      // …puis le texte se met en attente.
      gate.feed(0.0, step);
      gate.feed(0.0, step);
      expect(gate.voiced, const Duration(milliseconds: 1200));
      expect(gate.speaking, isFalse);
    });
  });

  group('niveaux du micro', () {
    test('le souffle d’une pièce calme ne fait pas avancer le texte', () {
      final source = MicrophoneLevelSource();
      final gate = VoiceGate();
      const step = Duration(milliseconds: 80);
      // Micro ouvert dans une pièce silencieuse : -62 à -55 dBFS.
      for (var i = 0; i < 200; i++) {
        source.pushDbfs(-62 + (i % 5) * 1.5);
        gate.feed(source.level, step);
      }
      expect(source.speaking, isFalse);
      expect(source.level, 0);
      expect(gate.voiced, Duration.zero);
    });

    test('du bruit de fond continu ne fait pas non plus avancer le texte', () {
      final source = MicrophoneLevelSource();
      final gate = VoiceGate();
      const step = Duration(milliseconds: 80);
      // Ventilateur / rue : niveau élevé mais stable.
      for (var i = 0; i < 300; i++) {
        source.pushDbfs(-40 + (i % 3) * 0.5);
        gate.feed(source.level, step);
      }
      expect(gate.voiced, Duration.zero);
    });

    test('la voix fait avancer le texte, puis le silence l’arrête', () {
      final source = MicrophoneLevelSource();
      final gate = VoiceGate();
      const step = Duration(milliseconds: 80);
      for (var i = 0; i < 60; i++) {
        source.pushDbfs(-58);
        gate.feed(source.level, step);
      }
      expect(gate.voiced, Duration.zero);

      // Parole : des syllabes entre -32 et -18 dBFS.
      for (var i = 0; i < 50; i++) {
        source.pushDbfs(-30 + (i % 6) * 2.0);
        gate.feed(source.level, step);
      }
      final afterSpeech = gate.voiced;
      expect(afterSpeech, greaterThan(const Duration(seconds: 2)));
      expect(source.speaking, isTrue);

      // Le silence ne fait plus avancer le texte (hors mémoire de fin de phrase).
      for (var i = 0; i < 60; i++) {
        source.pushDbfs(-58);
        gate.feed(source.level, step);
      }
      expect(gate.voiced - afterSpeech,
          lessThanOrEqualTo(const Duration(milliseconds: 500)));
      expect(gate.speaking, isFalse);
    });
  });

  group('taux d’échantillonnage déclaré', () {
    test('un entête cohérent n’est pas touché', () {
      final source = _tone(seconds: 2);
      final repaired =
          repairDeclaredRate(source, const Duration(seconds: 2, milliseconds: 100));
      expect(identical(repaired, source), isTrue);
    });

    test('un entête faux est corrigé pour retrouver la durée réelle', () {
      // Cas réel : l’appareil a capté 6 s à 48 kHz mais l’entête annonce
      // 16 kHz. Le fichier déclare donc 18 s (voix lue 3× trop vite).
      final source = _tone(seconds: 18, sampleRate: 16000);
      final repaired =
          repairDeclaredRate(source, const Duration(seconds: 6));
      expect(identical(repaired, source), isFalse);
      expect(repaired.sampleRate, closeTo(48000, 40));
      expect(repaired.duration.inMilliseconds, closeTo(6000, 20));
      expect(repaired.pcm, source.pcm);
    });
  });
}
