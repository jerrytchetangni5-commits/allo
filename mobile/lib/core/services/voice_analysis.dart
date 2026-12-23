import 'dart:math' as math;
import 'dart:typed_data';

import 'package:allo/core/models/voice_models.dart';

/// Analyse du ton de la voix et effets appliqués à l'échantillon enregistré.
///
/// Rien ici ne touche au réseau : on mesure les niveaux du micro pendant
/// l'enregistrement ([ToneAnalyzer]), puis on transforme le fichier WAV avec
/// une intensité d'effet ([WavAudio.applyToneEffect]) qui suit ces mesures.
/// Une voix monocorde garde donc un rendu constant (intensité 0), une voix
/// animée est davantage déformée.

/// Accumule les niveaux du micro (0–1) pendant l'enregistrement et en déduit
/// l'expressivité : variation relative des niveaux + amplitude dynamique.
class ToneAnalyzer {
  ToneAnalyzer({this.voicedThreshold = 0.08});

  final double voicedThreshold;
  final List<double> _voiced = <double>[];
  int _samples = 0;

  void reset() {
    _voiced.clear();
    _samples = 0;
  }

  void add(double level) {
    _samples++;
    if (level.isFinite && level >= voicedThreshold) {
      _voiced.add(level.clamp(0.0, 1.0));
    }
  }

  VoiceTone build() {
    if (_voiced.isEmpty || _samples == 0) return const VoiceTone.unknown();
    final mean = _voiced.reduce((a, b) => a + b) / _voiced.length;
    if (mean <= 0) return const VoiceTone.unknown();
    var variance = 0.0;
    for (final value in _voiced) {
      variance += (value - mean) * (value - mean);
    }
    variance /= _voiced.length;
    final cv = math.sqrt(variance) / mean;

    final sorted = List<double>.of(_voiced)..sort();
    final p10 = sorted[(sorted.length * 0.1).floor().clamp(0, sorted.length - 1)];
    final p90 = sorted[(sorted.length * 0.9).floor().clamp(0, sorted.length - 1)];
    final range = (p90 - p10).clamp(0.0, 1.0);

    // Calibrage parlé : cv ≈ 0,25 et dynamique ≈ 0,45 donnent ~0,55.
    final raw = 0.95 * cv + 0.85 * range;
    return VoiceTone(
      expressivity: ((raw - 0.12) / 0.62).clamp(0.0, 1.0),
      voicedRatio: (_voiced.length / _samples).clamp(0.0, 1.0),
      meanLevel: mean.clamp(0.0, 1.0),
    );
  }
}

/// Compare la durée annoncée par l'entête d'un WAV à la durée réellement
/// enregistrée (chronomètre). Si elles divergent, le taux déclaré est faux :
/// certains appareils enregistrent à un autre taux que celui demandé, ce qui
/// fait écouter la voix accélérée et plus aiguë. On renvoie alors le même
/// signal avec le taux corrigé, sinon [audio] tel quel.
WavAudio repairDeclaredRate(
  WavAudio audio,
  Duration recorded, {
  double tolerance = 0.25,
}) {
  final measured = recorded.inMicroseconds;
  final declared = audio.duration.inMicroseconds;
  if (measured < 400000 || declared <= 0) return audio;
  final ratio = declared / measured;
  if (ratio > 1 - tolerance && ratio < 1 + tolerance) return audio;
  // Taux réel = échantillons écrits / durée réelle.
  return audio.withSampleRate((audio.sampleRate * ratio).round());
}

/// Porte-parole simple : ne compte comme « parole » que les trames au-dessus
/// du seuil, en gardant une courte mémoire pour ne pas couper sur une
/// respiration. C'est ce temps « voix » qui fait avancer le texte à lire.
///
/// Le niveau attendu est déjà qualifié par [MicrophoneLevelSource] (0 hors
/// voix) : le seuil ne sert qu'à trancher les valeurs limites.
class VoiceGate {
  VoiceGate({
    this.threshold = 0.1,
    this.hold = const Duration(milliseconds: 420),
  });

  final double threshold;
  final Duration hold;
  Duration _voiced = Duration.zero;
  Duration _holdLeft = Duration.zero;

  Duration get voiced => _voiced;
  bool get speaking => _holdLeft > Duration.zero;

  void reset() {
    _voiced = Duration.zero;
    _holdLeft = Duration.zero;
  }

  /// À appeler à chaque trame de niveau ; renvoie la date de voix cumulée.
  Duration feed(double level, Duration dt) {
    if (level >= threshold) {
      _voiced += dt;
      _holdLeft = hold;
    } else if (_holdLeft > Duration.zero) {
      // Fin de phrase : on laisse encore avancer un peu, pour ne pas bloquer
      // sur la dernière syllabe ou une respiration.
      final step = dt <= _holdLeft ? dt : _holdLeft;
      _voiced += step;
      _holdLeft -= step;
    }
    return _voiced;
  }
}

/// Fichier WAV PCM 16 bits (mono ou stéréo), décodé en mémoire pour être
/// mesuré puis transformé. Aucun octet n'est écrit ailleurs qu'en temporaire.
class WavAudio {
  WavAudio({
    required this.sampleRate,
    required this.channels,
    required this.pcm,
  });

  final int sampleRate;
  final int channels;
  final Uint8List pcm;

  int get _blockAlign => channels * 2;

  int get sampleCount => pcm.lengthInBytes ~/ _blockAlign;

  Duration get duration => Duration(
        microseconds:
            (sampleCount * Duration.microsecondsPerSecond / sampleRate).round(),
      );

  /// Décode un WAV PCM 16 bits. Lève [FormatException] si le format est
  /// inattendu : l'appelant affiche alors un message honnête.
  static WavAudio decode(Uint8List bytes) {
    if (bytes.lengthInBytes < 44) {
      throw const FormatException('Fichier audio trop court');
    }
    final data = ByteData.sublistView(bytes);
    if (String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw const FormatException('Ce n’est pas un fichier WAV');
    }

    var offset = 12;
    var sampleRate = 44100;
    var channels = 1;
    var bits = 16;
    var dataStart = -1;
    var dataLength = 0;

    while (offset + 8 <= bytes.lengthInBytes) {
      final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final size = data.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ' && body + 16 <= bytes.lengthInBytes) {
        channels = data.getUint16(body + 2, Endian.little);
        sampleRate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        dataStart = body;
        dataLength = math.min(size, bytes.lengthInBytes - body);
        break;
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }

    if (dataStart < 0 || dataLength <= 0) {
      throw const FormatException('Données audio absentes');
    }
    if (bits != 16 || channels < 1 || channels > 2) {
      throw FormatException('Format audio non pris en charge ($bits bits, '
          '$channels canaux)');
    }
    return WavAudio(
      sampleRate: sampleRate,
      channels: channels,
      pcm: Uint8List.sublistView(bytes, dataStart, dataStart + dataLength),
    );
  }

  Uint8List encode() {
    final header = ByteData(44);
    void ascii(int at, String value) {
      for (var i = 0; i < value.length; i++) {
        header.setUint8(at + i, value.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    header.setUint32(4, 36 + pcm.lengthInBytes, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little); // PCM
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * _blockAlign, Endian.little);
    header.setUint16(32, _blockAlign, Endian.little);
    header.setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    header.setUint32(40, pcm.lengthInBytes, Endian.little);

    final out = Uint8List(44 + pcm.lengthInBytes);
    out.setRange(0, 44, header.buffer.asUint8List());
    out.setRange(44, out.length, pcm);
    return out;
  }

  /// Recopie le signal en changeant le taux d'échantillonnage déclaré, sans
  /// toucher aux octets. Sert à réparer les fichiers dont l'entête annonce un
  /// taux faux : la relecture retrouve alors la durée et la hauteur d'origine.
  WavAudio withSampleRate(int rate) => WavAudio(
        sampleRate: rate.clamp(8000, 96000),
        channels: channels,
        pcm: pcm,
      );

  /// Applique l'effet vocal dont l'intensité suit le ton mesuré.
  ///
  /// * intensité 0 → fichier rendu tel quel (voix constante, aucune déformation) ;
  /// * intensité haute → vibrato + trémolo + légère résonance métallique.
  WavAudio applyToneEffect(VoiceTone tone) {
    final intensity = tone.effectIntensity.clamp(0.0, 1.0);
    if (intensity <= 0) return this;

    final rate = 4.2 + 3.4 * intensity; // Hz, vibrato plus vif si animé
    final baseDelay = (0.011 * sampleRate).round();
    final depth = (0.007 * sampleRate * intensity).round();
    final combDelay = (0.0065 * sampleRate).round();
    final mix = 0.25 + 0.55 * intensity;
    final tremolo = 0.32 * intensity;

    final src = ByteData.sublistView(pcm);
    final out = Uint8List.fromList(pcm);
    final outData = ByteData.sublistView(out);
    final count = sampleCount;
    final frames = count;
    final gainNorm = 1.0 / (1.0 + 0.55 * intensity);

    for (var n = 0; n < frames; n++) {
      final t = n / sampleRate;
      final wobble = math.sin(2 * math.pi * rate * t);
      final delayFrames = baseDelay + (depth * wobble).round();
      final readFrame = n - delayFrames;
      final trem = 1.0 - tremolo * (0.5 + 0.5 * math.sin(2 * math.pi * 5.1 * t));
      final combFrame = n - combDelay;

      for (var c = 0; c < channels; c++) {
        final index = n * _blockAlign + c * 2;
        final dry = src.getInt16(index, Endian.little).toDouble();

        var wet = 0.0;
        if (readFrame >= 0) {
          wet = src.getInt16(readFrame * _blockAlign + c * 2, Endian.little)
              .toDouble();
        }
        var comb = 0.0;
        if (combFrame >= 0) {
          comb = outData
              .getInt16(combFrame * _blockAlign + c * 2, Endian.little)
              .toDouble();
        }

        final mixed = (dry * (1 - mix) + wet * mix) * trem +
            0.34 * intensity * comb * 0.5;
        final value = (mixed * gainNorm).round().clamp(-32768, 32767);
        outData.setInt16(index, value, Endian.little);
      }
    }

    return WavAudio(sampleRate: sampleRate, channels: channels, pcm: out);
  }
}
