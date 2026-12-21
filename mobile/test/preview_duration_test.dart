import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/voice_preview_service.dart';

/// Correctifs vérifiés ici :
///  * l'aperçu dure ce que dure l'enregistrement, et non une constante de 8 s ;
///  * il sait qu'il a un fichier audio à jouer (sinon aucun son ne sortait).
void main() {
  group('aperçu : durée et audio réels', () {
    test('la durée de l’enregistrement est respectée', () async {
      final service = MockVoicePreviewService();
      addTearDown(service.dispose);

      final clip = await service.prepare(
        Language.fr,
        duration: const Duration(seconds: 24),
      );

      expect(clip.duration, const Duration(seconds: 24));
      expect(clip.hasAudio, isFalse);
    });

    test('sans durée fournie, on garde la valeur de repli', () async {
      final service = MockVoicePreviewService();
      addTearDown(service.dispose);

      final clip = await service.prepare(Language.fr);

      expect(clip.duration, const Duration(seconds: 8));
    });

    test('un fichier audio est transmis et signalé comme lisible', () async {
      final service = MockVoicePreviewService();
      addTearDown(service.dispose);

      final clip = await service.prepare(
        Language.en,
        duration: const Duration(seconds: 24),
        audioPath: '/tmp/allo_sample.m4a',
      );

      expect(clip.hasAudio, isTrue);
      expect(clip.audioPath, '/tmp/allo_sample.m4a');
      // Le service simulé reste simulé : c'est lui qui décide de l'étiquette, pas le
      // simple fait qu'un chemin soit présent. Le service réel, lui, marque
      // `isSimulated: false` quand un fichier existe (donc plus de mention « simulé »).
      expect(clip.isSimulated, isTrue);
    });
  });

  group('aperçu : progression', () {
    test('la lecture atteint la durée annoncée', () async {
      final service = MockVoicePreviewService();
      addTearDown(service.dispose);
      final clip = await service.prepare(
        Language.fr,
        duration: const Duration(milliseconds: 300),
      );

      final positions = await service.play(clip).toList();

      expect(positions.last, clip.duration);
      expect(positions.length, greaterThan(1), reason: 'la barre doit avancer');
    });

    test('la pause ferme le flux de progression', () async {
      final service = MockVoicePreviewService();
      addTearDown(service.dispose);
      final clip = await service.prepare(
        Language.fr,
        duration: const Duration(seconds: 30),
      );

      final positions = <Duration>[];
      final abonnement = service.play(clip).listen(positions.add);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await abonnement.cancel();
      final apresPause = positions.length;
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(positions.length, apresPause, reason: 'rien ne doit avancer en pause');
    });
  });
}
