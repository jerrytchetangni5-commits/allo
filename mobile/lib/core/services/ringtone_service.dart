import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';

/// Sonnerie d'appel entrant, générée à la volée.
///
/// Pourquoi générer le son plutôt que livrer un fichier : aucun asset à
/// versionner, aucune licence audio à gérer, et le motif reste testable (voir
/// `test/ringtone_test.dart`). Le motif reproduit une sonnerie d'appel
/// classique : deux impulsions rapprochées, puis un silence.
Uint8List ringtoneWav({int sampleRate = 22100, double loudness = 0.35}) {
  // Motif : 0,4 s de sonnerie, 0,2 s de silence, 0,4 s de sonnerie, 2 s de pause.
  const motif = <double>[0.4, 0.2, 0.4, 2.0];
  const frequences = <double>[440.0, 480.0]; // tonalité d'appel européenne

  final total = motif.fold<double>(0, (somme, duree) => somme + duree);
  final echantillons = (total * sampleRate).round();
  final donnees = Int16List(echantillons);

  var index = 0;
  var phase = 0;
  for (final duree in motif) {
    final nombre = (duree * sampleRate).round();
    final sonne = phase.isEven;
    for (var i = 0; i < nombre && index < echantillons; i++, index++) {
      if (!sonne) continue;
      final t = i / sampleRate;
      var valeur = 0.0;
      for (final frequence in frequences) {
        valeur += math.sin(2 * math.pi * frequence * t);
      }
      valeur = valeur / frequences.length * loudness * 32767;
      donnees[index] = valeur.clamp(-32768, 32767).toInt();
    }
    phase++;
  }

  return _envelopperWav(donnees, sampleRate);
}

/// En-tête WAV PCM 16 bits monocanal, suivi des échantillons.
Uint8List _envelopperWav(Int16List echantillons, int sampleRate) {
  final octetsDonnees = echantillons.buffer.asUint8List();
  final entete = ByteData(44);

  void texte(int position, String valeur) {
    for (var i = 0; i < valeur.length; i++) {
      entete.setUint8(position + i, valeur.codeUnitAt(i));
    }
  }

  texte(0, 'RIFF');
  entete.setUint32(4, 36 + octetsDonnees.length, Endian.little);
  texte(8, 'WAVE');
  texte(12, 'fmt ');
  entete.setUint32(16, 16, Endian.little); // taille du bloc fmt
  entete.setUint16(20, 1, Endian.little); // PCM
  entete.setUint16(22, 1, Endian.little); // monocanal
  entete.setUint32(24, sampleRate, Endian.little);
  entete.setUint32(28, sampleRate * 2, Endian.little); // octets par seconde
  entete.setUint16(32, 2, Endian.little); // alignement
  entete.setUint16(34, 16, Endian.little); // bits par échantillon
  texte(36, 'data');
  entete.setUint32(40, octetsDonnees.length, Endian.little);

  final sortie = Uint8List(44 + octetsDonnees.length);
  sortie.setRange(0, 44, entete.buffer.asUint8List());
  sortie.setRange(44, sortie.length, octetsDonnees);
  return sortie;
}

/// Joue la sonnerie en boucle tant que l'appel sonne.
///
/// Sans ce service, l'écran d'appel entrant ne produisait qu'une vibration :
/// aucun son n'existait dans le code, d'où l'impression de « rien ».
class RingtonePlayer {
  RingtonePlayer({AudioPlayer? player}) : _player = player ?? AudioPlayer();

  final AudioPlayer _player;
  String? _chemin;
  bool _joue = false;

  bool get isPlaying => _joue;

  /// Démarre la sonnerie (idempotent : un second appel ne la superpose pas).
  Future<void> start() async {
    if (_joue) return;
    try {
      final fichier = File('${Directory.systemTemp.path}/allo_ringtone.wav');
      if (!fichier.existsSync()) {
        await fichier.writeAsBytes(ringtoneWav(), flush: true);
      }
      _chemin ??= fichier.path;
      await _player.setLoopMode(LoopMode.one);
      await _player.setVolume(1);
      await _player.setFilePath(_chemin!);
      _joue = true;
      unawaited(_player.play());
    } catch (_) {
      // Pas de sortie audio disponible : la vibration reste, on ne bloque pas.
      _joue = false;
    }
  }

  /// Arrête la sonnerie (réponse, refus, ou sortie de l'écran).
  Future<void> stop() async {
    if (!_joue) return;
    _joue = false;
    try {
      await _player.pause();
      await _player.seek(Duration.zero);
    } catch (_) {
      // Un lecteur déjà arrêté ne doit pas faire échouer la navigation.
    }
  }

  Future<void> dispose() async {
    await stop();
    await _player.dispose();
  }
}
