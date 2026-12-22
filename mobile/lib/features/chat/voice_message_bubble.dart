import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/voice_message.dart';
import '../../services/voice_repository.dart';

class VoiceMessageBubble extends StatefulWidget {
  const VoiceMessageBubble({
    super.key,
    required this.conversationId,
    required this.voice,
  });

  final String conversationId;
  final VoiceMessage voice;

  @override
  State<VoiceMessageBubble> createState() => _VoiceMessageBubbleState();
}

class _VoiceMessageBubbleState extends State<VoiceMessageBubble> {
  late final VoiceRepository _repo;
  late final AudioPlayer _player;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = VoiceRepository.create();
    _player = AudioPlayer();
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _play(String kind) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final url = await _repo.signedUrl(
        conversationId: widget.conversationId,
        messageId: widget.voice.messageId,
        kind: kind,
      );
      await _player.setUrl(url);
      await _player.play();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Lecture impossible: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = widget.voice;
    final color = voice.hasError
        ? Colors.red.shade50
        : voice.isReady
            ? const Color(0xFFE8F5E9)
            : const Color(0xFFFFF8E1);

    return Card(
      color: color,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.mic, size: 18),
                const SizedBox(width: 6),
                Text(
                  'Note vocale · ${voice.statut}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            if (voice.transcription != null &&
                voice.transcription!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Transcription : ${voice.transcription}'),
            ],
            if (voice.traduction != null &&
                voice.traduction!.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Traduction : ${voice.traduction}'),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _loading ? null : () => _play('original'),
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Original'),
                ),
                OutlinedButton.icon(
                  onPressed: voice.isReady || _loading
                      ? null
                      : () => _play('translated'),
                  icon: const Icon(Icons.translate, size: 18),
                  label: const Text('Traduit'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
