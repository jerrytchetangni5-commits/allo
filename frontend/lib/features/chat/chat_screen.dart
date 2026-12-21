import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/conversation.dart';
import '../../models/message.dart';
import '../../models/voice_message.dart';
import '../../services/chat_repository.dart';
import '../../services/profile_repository.dart';
import '../../services/voice_repository.dart';
import 'voice_message_bubble.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversation});

  final Conversation conversation;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final ChatRepository _repo;
  late final VoiceRepository _voiceRepo;
  late final String _myId;
  late final List<Message> _messages;
  late final RealtimeChannel _channel;
  late final RealtimeChannel _voiceChannel;
  String _myLangue = 'fr';

  final Map<String, VoiceMessage> _voiceById = {};
  final AudioRecorder _recorder = AudioRecorder();
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  bool _loading = true;
  bool _sending = false;
  bool _recording = false;
  bool _voiceSending = false;

  @override
  void initState() {
    super.initState();
    final client = Supabase.instance.client;
    _repo = ChatRepository(client);
    _voiceRepo = VoiceRepository.create();
    _myId = client.auth.currentUser?.id ?? '';
    _messages = [];
    _load();
    _channel = _repo.subscribeToMessages(
      widget.conversation.id,
      _onRealtimeInsert,
    );
    _voiceChannel = _voiceRepo.subscribeToVoiceMessages(_onVoiceChanged);
  }

  @override
  void dispose() {
    Supabase.instance.client
      ..removeChannel(_channel)
      ..removeChannel(_voiceChannel);
    unawaited(_recorder.dispose());
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final items = await _repo.listMessages(widget.conversation.id);
      final voices =
          await _voiceRepo.listForMessages(items.map((m) => m.id).toSet());
      final profile =
          await ProfileRepository(Supabase.instance.client).getMyProfile();
      if (!mounted) return;
      _myLangue = profile?.langue ?? 'fr';
      setState(() {
        _messages
          ..clear()
          ..addAll(items);
        _voiceById
          ..clear()
          ..addEntries(voices.map((v) => MapEntry(v.messageId, v)));
        _loading = false;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  void _onRealtimeInsert(Message message) {
    if (!mounted) return;
    if (_messages.any((m) => m.id == message.id)) return;
    setState(() => _messages.add(message));
    _scrollToBottom();
  }

  void _onVoiceChanged(VoiceMessage voice) {
    if (!mounted) return;
    if (!_messages.any((m) => m.id == voice.messageId)) return;
    setState(() => _voiceById[voice.messageId] = voice);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final message = await _repo.sendMessage(
        conversationId: widget.conversation.id,
        contenu: text,
        langueOriginale: _myLangue,
      );
      if (!mounted) return;
      _controller.clear();
      if (!_messages.any((m) => m.id == message.id)) {
        setState(() => _messages.add(message));
      }
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _startRecording() async {
    final granted = await _recorder.hasPermission();
    if (!granted) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Permission micro refusée')),
      );
      return;
    }
    final temp = await getTemporaryDirectory();
    final fileName =
        'voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    final path = '${temp.path}/$fileName';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc),
      path: path,
    );
    if (!mounted) return;
    setState(() => _recording = true);
  }

  Future<void> _stopRecording() async {
    final path = await _recorder.stop();
    if (!mounted) setState(() => _recording = false);
    if (path == null) return;

    setState(() => _voiceSending = true);
    try {
      final destination = widget.conversation.other?.langue ?? 'en';
      await _voiceRepo.sendVoiceNote(
        conversationId: widget.conversation.id,
        filePath: path,
        langueOriginale: _myLangue,
        langueDestination: destination,
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _voiceSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final langue = widget.conversation.other?.langue ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.conversation.title),
            if (langue.isNotEmpty)
              Text(
                'Langue : $langue',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? const Center(child: Text('Aucun message'))
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(12),
                        itemCount: _messages.length,
                        itemBuilder: (context, i) =>
                            _buildBubble(_messages[i]),
                      ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        hintText: 'Écrire un message…',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: _voiceSending || _sending
                        ? null
                        : (_recording ? _stopRecording : _startRecording),
                    icon: _recording
                        ? const Icon(Icons.stop)
                        : const Icon(Icons.mic),
                    tooltip: _recording
                        ? 'Arrêter et envoyer'
                        : 'Envoyer une note vocale',
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending || _voiceSending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBubble(Message message) {
    final mine = message.senderId == _myId;
    final voice = _voiceById[message.id];

    return Column(
      crossAxisAlignment:
          mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75,
            ),
            decoration: BoxDecoration(
              color: mine ? const Color(0xFFDCF8C6) : Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(12),
                topRight: const Radius.circular(12),
                bottomLeft: Radius.circular(mine ? 12 : 0),
                bottomRight: Radius.circular(mine ? 0 : 12),
              ),
              boxShadow: const [
                BoxShadow(color: Colors.black12, blurRadius: 3),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(message.contenu),
                const SizedBox(height: 4),
                Text(
                  '${DateFormat.Hm().format((message.createdAt ?? DateTime.now()).toLocal())} · ${message.langueOriginale}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        if (voice != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.85,
            ),
            child: VoiceMessageBubble(
              conversationId: widget.conversation.id,
              voice: voice,
            ),
          ),
      ],
    );
  }
}
