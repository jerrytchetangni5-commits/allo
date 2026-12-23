import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/utils/loadable.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/chats/providers/chats_providers.dart';
import 'package:allo/features/conversation/repositories/messages_repository.dart';
import 'package:allo/features/conversation/repositories/voice_relay_gateway.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/conversation.dart';
import 'package:allo/shared/models/voice_note.dart';

final messagesRepositoryProvider = Provider<MessagesRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoMessagesRepository(ref.watch(demoBackendProvider));
  }
  return SupabaseMessagesRepository(
    requireSupabase(ref).client,
    VoiceRelayGateway(ref.watch(apiClientProvider)),
  );
});

@immutable
class ConversationState {
  const ConversationState({
    this.conversation,
    this.messages = const Loadable.loading(),
  });

  final Conversation? conversation;
  final Loadable<List<ChatMessage>> messages;

  List<ChatMessage> get items => messages.data ?? const <ChatMessage>[];
}

int _rank(MessageDelivery delivery) => switch (delivery) {
      MessageDelivery.sending => 0,
      MessageDelivery.failed => 0,
      MessageDelivery.sent => 1,
      MessageDelivery.delivered => 2,
      MessageDelivery.read => 3,
    };

/// Fusionne [incoming] dans [list] : remplace le message du même `id` ou du
/// même `clientId` (message optimiste → confirmé), sans jamais faire reculer
/// un accusé (un « lu » n'est pas écrasé par un « envoyé » tardif).
@visibleForTesting
List<ChatMessage> mergeMessage(List<ChatMessage> list, ChatMessage incoming) {
  final next = List<ChatMessage>.of(list);
  var index = next.indexWhere((m) => m.id == incoming.id);
  if (index < 0 && incoming.clientId != null) {
    index = next.indexWhere((m) => m.clientId == incoming.clientId);
  }
  if (index >= 0) {
    final existing = next[index];
    final keepDelivery = incoming.delivery != MessageDelivery.failed &&
        _rank(existing.delivery) > _rank(incoming.delivery);
    next[index] =
        keepDelivery ? incoming.withDelivery(existing.delivery) : incoming;
  } else {
    next.add(incoming);
  }
  next.sort((a, b) => a.createdAt.compareTo(b.createdAt));
  return next;
}

/// Logique de l'écran de conversation : chargement, temps réel, envoi
/// optimiste, nouvelle tentative. Les widgets ne parlent qu'à ce contrôleur.
class ConversationController extends Notifier<ConversationState> {
  late MessagesRepository _repository;
  String? _conversationId;
  StreamSubscription<ChatMessage>? _subscription;
  final List<ChatMessage> _early = [];
  final Map<String, RecordedVoiceNote> _pendingVoice = {};
  int _generation = 0;
  int _sequence = 0;
  bool _disposed = false;

  @override
  ConversationState build() {
    _disposed = false;
    _repository = ref.watch(messagesRepositoryProvider);
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      _subscription?.cancel();
      if (_conversationId != null) _repository.setActive(null);
    });
    return const ConversationState();
  }

  String? get conversationId => _conversationId;

  /// Ouvre une conversation : charge l'historique et s'abonne au temps réel.
  /// L'abonnement est pris AVANT le chargement pour ne perdre aucun message.
  Future<void> open(String conversationId) async {
    if (_conversationId == conversationId) return;
    _conversationId = conversationId;
    final generation = ++_generation;
    _early.clear();
    await _subscription?.cancel();
    if (_disposed) return;
    state = const ConversationState();
    _repository.setActive(conversationId);
    _subscription = _repository
        .watch(conversationId)
        .listen(_onEvent, onError: (Object _) {});
    try {
      final conversation =
          await ref.read(conversationsRepositoryProvider).byId(conversationId);
      final messages = await _repository.fetch(conversationId);
      if (generation != _generation || _disposed) return;
      var merged = messages;
      for (final message in _early) {
        merged = mergeMessage(merged, message);
      }
      _early.clear();
      state = ConversationState(
        conversation: conversation,
        messages: Loadable.data(merged),
      );
      unawaited(_markRead());
    } catch (error) {
      if (generation != _generation || _disposed) return;
      state = ConversationState(
        messages: Loadable.error(AppFailure.from(error)),
      );
    }
  }

  /// Relance le chargement après une erreur.
  Future<void> reload() async {
    final id = _conversationId;
    if (id == null) return;
    _conversationId = null;
    await open(id);
  }

  void _onEvent(ChatMessage message) {
    if (_disposed) return;
    if (!state.messages.hasData) {
      _early.add(message);
      return;
    }
    _put(message);
    final me = ref.read(currentUserIdProvider);
    if (me != null && message.senderId != me) unawaited(_markRead());
  }

  Future<void> _markRead() async {
    final id = _conversationId;
    if (id == null) return;
    try {
      await _repository.markRead(id);
    } catch (_) {
      // Non bloquant : le prochain événement retentera.
    }
  }

  void _put(ChatMessage message) {
    if (_disposed || !state.messages.hasData) return;
    state = ConversationState(
      conversation: state.conversation,
      messages: Loadable.data(mergeMessage(state.items, message)),
    );
  }

  String _newClientId() =>
      'c-${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';

  // ═══ Envoi ══════════════════════════════════════════════════════════════
  Future<void> sendText(String raw) async {
    final text = raw.trim();
    final id = _conversationId;
    final profile = ref.read(profileProvider).value;
    if (text.isEmpty || id == null || profile == null) return;
    final clientId = _newClientId();
    final optimistic = TextMessage(
      id: 'local-$clientId',
      conversationId: id,
      senderId: profile.id,
      createdAt: DateTime.now(),
      delivery: MessageDelivery.sending,
      text: text,
      language: profile.language,
      clientId: clientId,
    );
    _put(optimistic);
    await _deliverText(optimistic);
  }

  Future<void> _deliverText(TextMessage message) async {
    try {
      final sent = await _repository.sendText(
        conversationId: message.conversationId,
        text: message.text,
        clientId: message.clientId!,
        language: message.language,
      );
      _put(sent);
    } catch (_) {
      _put(message.withDelivery(MessageDelivery.failed));
    }
  }

  /// Envoie une note vocale. L'appel retourne dès que l'envoi est parti : la
  /// version traduite arrive plus tard, par le temps réel.
  Future<void> sendVoice(RecordedVoiceNote note) async {
    final id = _conversationId;
    final profile = ref.read(profileProvider).value;
    final conversation = state.conversation;
    if (id == null || profile == null || conversation == null) return;
    final clientId = _newClientId();
    final optimistic = VoiceMessage(
      id: 'local-$clientId',
      conversationId: id,
      senderId: profile.id,
      createdAt: DateTime.now(),
      delivery: MessageDelivery.sending,
      clientId: clientId,
      note: VoiceNote(
        originalLanguage: profile.language,
        originalDuration: note.duration,
        peaks: note.peaks,
        peaksSimulated: note.simulated,
        stage: VoiceStage.uploading,
        originalAudio: note.path != null
            ? AudioRef.local(note.path!)
            : AudioRef.simulated('demo/local/$clientId'),
      ),
    );
    _pendingVoice[clientId] = note;
    _put(optimistic);
    await _deliverVoice(optimistic, note, conversation);
  }

  Future<void> _deliverVoice(
    VoiceMessage message,
    RecordedVoiceNote note,
    Conversation conversation,
  ) async {
    final profile = ref.read(profileProvider).value;
    if (profile == null) return;
    try {
      final sent = await _repository.sendVoice(
        conversationId: message.conversationId,
        note: note,
        clientId: message.clientId!,
        senderLanguage: profile.language,
        recipientLanguage: conversation.contact.language,
      );
      _pendingVoice.remove(message.clientId);
      _put(sent);
    } catch (error) {
      final failure = AppFailure.from(error);
      _put(
        message
            .withNote(message.note.copyWith(
              stage: VoiceStage.failed,
              failureMessage: failure.message,
            ))
            .withDelivery(MessageDelivery.failed),
      );
    }
  }

  /// Renvoie un message dont la transmission a échoué.
  Future<void> retry(String messageId) async {
    final index = state.items.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    final message = state.items[index];
    if (message.delivery != MessageDelivery.failed) return;
    switch (message) {
      case TextMessage():
        final sending = message.withDelivery(MessageDelivery.sending);
        _put(sending);
        await _deliverText(sending);
      case VoiceMessage():
        final note = _pendingVoice[message.clientId];
        final conversation = state.conversation;
        if (note == null || conversation == null) return;
        final sending = message
            .withNote(message.note.copyWith(
              stage: VoiceStage.uploading,
              clearFailure: true,
            ))
            .withDelivery(MessageDelivery.sending);
        _put(sending);
        await _deliverVoice(sending, note, conversation);
    }
  }
}

final conversationControllerProvider =
    NotifierProvider.autoDispose<ConversationController, ConversationState>(
  ConversationController.new,
);
