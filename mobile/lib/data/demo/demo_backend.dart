import 'dart:async';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/utils/validators.dart';
import 'package:allo/data/demo/demo_social_data.dart';
import 'package:allo/features/auth/models/auth_models.dart';
import 'package:allo/shared/models/call_log_entry.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/conversation.dart';
import 'package:allo/shared/models/user_profile.dart';
import 'package:allo/shared/models/voice_note.dart';

class _Credentials {
  _Credentials({
    required this.userId,
    required this.password,
    this.email,
    this.phone,
  });

  final String userId;
  final String password;
  final String? email;
  final String? phone;
}

class _ConversationRecord {
  _ConversationRecord({
    required this.id,
    required this.contactId,
    required this.updatedAt,
    this.unread = 0,
  });

  final String id;
  final String contactId;
  DateTime updatedAt;
  int unread;
}

/// FAUX BACKEND de démonstration : une seule source de vérité en mémoire pour
/// l'authentification, les profils, les contacts, les conversations, les
/// messages, les appels et le profil vocal. Il rejoue ce que fera Supabase
/// (accusés d'envoi, réponses, traitement des notes vocales) avec des minuteurs.
/// Rien ne quitte l'appareil et rien n'est une vraie opération serveur.
class DemoBackend {
  DemoBackend({
    DateTime Function()? now,
    bool Function(String contactId)? isOnline,
    this.latency = const Duration(milliseconds: 450),
  })  : _now = now ?? DateTime.now,
        _isOnline = isOnline ??
            ((id) => DemoSocialData.onlineAtStart.contains(id)) {
    _seed();
  }

  final DateTime Function() _now;
  final bool Function(String contactId) _isOnline;

  /// Latence simulée de chaque opération (réduite dans les tests).
  final Duration latency;

  final List<Timer> _timers = [];
  bool _disposed = false;
  int _sequence = 0;

  // --- état -----------------------------------------------------------------
  final List<_Credentials> _credentials = [];
  final Map<String, UserProfile> _profiles = {};
  String? _sessionUserId;
  SignUpData? _pendingSignUp;
  final StreamController<AuthSession?> _sessions =
      StreamController<AuthSession?>.broadcast();

  final Map<String, _ConversationRecord> _conversations = {};
  final Map<String, List<ChatMessage>> _messages = {};
  final StreamController<void> _conversationsChanged =
      StreamController<void>.broadcast();
  final StreamController<ChatMessage> _messageEvents =
      StreamController<ChatMessage>.broadcast();
  String? _activeConversationId;
  final Map<String, int> _replyBudget = {};
  final Set<String> _failedOnce = {};
  bool _mateoVoiceSent = false;

  final List<CallLogEntry> _callLog = [];
  final StreamController<void> _callLogChanged =
      StreamController<void>.broadcast();

  // --- utilitaires ----------------------------------------------------------
  String _nextId(String prefix) => '$prefix-${++_sequence}';

  Future<void> _wait([int factor = 1]) =>
      Future<void>.delayed(latency * factor);

  void _later(Duration delay, void Function() action) {
    _timers.add(Timer(delay, () {
      if (!_disposed) action();
    }));
  }

  // ═══ Authentification ═══════════════════════════════════════════════════
  AuthSession? get currentSession => _sessionFor(_sessionUserId);

  Stream<AuthSession?> get sessionChanges => _sessions.stream;

  AuthSession? _sessionFor(String? userId) {
    if (userId == null) return null;
    for (final c in _credentials) {
      if (c.userId == userId) {
        return AuthSession(userId: userId, email: c.email, phone: c.phone);
      }
    }
    return null;
  }

  AuthSession _startSession(String userId) {
    _sessionUserId = userId;
    final session = _sessionFor(userId)!;
    if (!_sessions.isClosed) _sessions.add(session);
    return session;
  }

  Future<AuthSession> signInWithEmail(String email, String password) async {
    await _wait();
    final normalized = email.trim().toLowerCase();
    for (final c in _credentials) {
      if (c.email == normalized && c.password == password) {
        return _startSession(c.userId);
      }
    }
    throw const AppFailure(
      FailureKind.invalidCredentials,
      'E-mail ou mot de passe incorrect.',
    );
  }

  Future<SignUpOutcome> signUp(SignUpData data) async {
    await _wait();
    final email = data.email?.trim().toLowerCase();
    final phone =
        data.phone == null ? null : Validators.normalizePhone(data.phone!);
    final username = data.username?.trim();
    const exists = AppFailure(
      FailureKind.userExists,
      'Un compte existe déjà avec ces informations.',
    );
    if (email != null &&
        email.isNotEmpty &&
        _credentials.any((c) => c.email == email)) {
      throw exists;
    }
    if (phone != null &&
        phone.isNotEmpty &&
        _credentials.any((c) => c.phone == phone)) {
      throw exists;
    }
    if (username != null &&
        username.isNotEmpty &&
        _profiles.values.any(
          (p) => p.username?.toLowerCase() == username.toLowerCase(),
        )) {
      throw const AppFailure(
        FailureKind.userExists,
        'Cet identifiant est déjà pris.',
      );
    }
    if (data.password.length < AlloConfig.minPasswordLength) {
      throw const AppFailure(
        FailureKind.weakPassword,
        'Ce mot de passe est trop court.',
      );
    }
    if (data.usesPhone) {
      _pendingSignUp = data;
      return OtpRequired(phone ?? '');
    }
    return SignedUp(_createAccount(data, email: email, phone: null));
  }

  AuthSession _createAccount(
    SignUpData data, {
    required String? email,
    required String? phone,
  }) {
    final id = _nextId('demo-user');
    final skip = AlloConfig.skipOnboarding;
    _credentials.add(
      _Credentials(
        userId: id,
        password: data.password,
        email: email,
        phone: phone,
      ),
    );
    _profiles[id] = UserProfile(
      id: id,
      displayName: data.displayName.trim(),
      username: (data.username ?? '').trim().isEmpty
          ? null
          : data.username!.trim(),
      email: email,
      phone: phone,
      language: data.language,
      voiceStatus: skip ? VoiceProfileStatus.ready : VoiceProfileStatus.none,
      voiceProfileId: skip ? 'demo-voice-$id' : null,
      voiceOnboardingRequired: !skip,
    );
    return _startSession(id);
  }

  Future<void> requestPhoneOtp(String phone) => _wait();

  Future<AuthSession> verifyOtp({
    required String phone,
    required String code,
    required bool isSignUp,
  }) async {
    await _wait();
    if (code.trim() != DemoSocialData.demoOtp) {
      throw const AppFailure(
        FailureKind.otpInvalid,
        'Code incorrect ou expiré. Vérifiez le SMS reçu.',
      );
    }
    final normalized = Validators.normalizePhone(phone);
    if (isSignUp) {
      final pending = _pendingSignUp;
      if (pending == null) throw AppFailure.unknown();
      _pendingSignUp = null;
      return _createAccount(pending, email: null, phone: normalized);
    }
    for (final c in _credentials) {
      if (c.phone == normalized) return _startSession(c.userId);
    }
    throw const AppFailure(
      FailureKind.invalidCredentials,
      'Aucun compte n’est associé à ce numéro. Inscrivez-vous d’abord.',
    );
  }

  Future<void> signOut() async {
    _sessionUserId = null;
    if (!_sessions.isClosed) _sessions.add(null);
  }

  // ═══ Profil ═════════════════════════════════════════════════════════════
  UserProfile _me() {
    final id = _sessionUserId;
    final profile = id == null ? null : _profiles[id];
    if (profile == null) throw AppFailure.unauthorized();
    return profile;
  }

  String get _myId => _sessionUserId ?? DemoSocialData.meId;

  Future<UserProfile> fetchMyProfile() async {
    await _wait();
    return _me();
  }

  Future<UserProfile> updateLanguage(Language language) async {
    await _wait();
    final profile = _me().copyWith(language: language);
    _profiles[profile.id] = profile;
    return profile;
  }

  Future<UserProfile> updateDisplayName(String name) async {
    await _wait();
    final profile = _me().copyWith(displayName: name.trim());
    _profiles[profile.id] = profile;
    return profile;
  }

  /// Reflète le statut vocal décidé par le parcours du Membre 5.
  void setVoiceStatus(VoiceProfileStatus status) {
    final id = _sessionUserId;
    final profile = id == null ? null : _profiles[id];
    if (id == null || profile == null) return;
    _profiles[id] = status == VoiceProfileStatus.none
        ? profile.copyWith(voiceStatus: status, clearVoiceProfileId: true)
        : profile.copyWith(
            voiceStatus: status,
            voiceOnboardingRequired: false,
            voiceProfileId: profile.voiceProfileId ?? 'demo-voice-$id',
          );
  }

  Future<DeletionReceipt> deleteVoiceProfile() async {
    await _wait(3);
    setVoiceStatus(VoiceProfileStatus.none);
    return const DeletionReceipt(
      serverConfirmed: false,
      message: 'Mode démonstration : suppression simulée, aucun serveur '
          'n’a été contacté.',
    );
  }

  // ═══ Contacts ═══════════════════════════════════════════════════════════
  Future<List<Contact>> fetchContacts() async {
    await _wait();
    return List<Contact>.of(DemoSocialData.contacts);
  }

  Contact? _contact(String id) {
    for (final contact in DemoSocialData.contacts) {
      if (contact.id == id) return contact;
    }
    return null;
  }

  // ═══ Conversations ══════════════════════════════════════════════════════
  Stream<void> get conversationsChanged => _conversationsChanged.stream;

  Conversation _toConversation(_ConversationRecord record) {
    final messages = _messages[record.id] ?? const <ChatMessage>[];
    return Conversation(
      id: record.id,
      contact: _contact(record.contactId)!,
      updatedAt: record.updatedAt,
      unreadCount: record.unread,
      lastMessage: messages.isEmpty ? null : messages.last,
    );
  }

  Future<List<Conversation>> fetchConversations() async {
    await _wait();
    final list = _conversations.values.map(_toConversation).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  Future<Conversation?> conversationById(String id) async {
    final record = _conversations[id];
    return record == null ? null : _toConversation(record);
  }

  Future<Conversation> openOrCreateWith(String contactId) async {
    await _wait();
    for (final record in _conversations.values) {
      if (record.contactId == contactId) return _toConversation(record);
    }
    if (_contact(contactId) == null) {
      throw const AppFailure(FailureKind.notFound, 'Contact introuvable.');
    }
    final record = _ConversationRecord(
      id: 'conv-$contactId',
      contactId: contactId,
      updatedAt: _now(),
    );
    _conversations[record.id] = record;
    _messages[record.id] = [];
    if (!_conversationsChanged.isClosed) _conversationsChanged.add(null);
    return _toConversation(record);
  }

  // ═══ Messages ═══════════════════════════════════════════════════════════
  Future<List<ChatMessage>> fetchMessages(String conversationId) async {
    await _wait();
    return List<ChatMessage>.of(
      _messages[conversationId] ?? const <ChatMessage>[],
    );
  }

  Stream<ChatMessage> messageEvents(String conversationId) =>
      _messageEvents.stream.where((m) => m.conversationId == conversationId);

  void _store(ChatMessage message, {bool notify = true}) {
    final list = _messages.putIfAbsent(message.conversationId, () => []);
    final index = list.indexWhere((m) => m.id == message.id);
    if (index >= 0) {
      list[index] = message;
    } else {
      list.add(message);
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    final record = _conversations[message.conversationId];
    if (record != null && message.createdAt.isAfter(record.updatedAt)) {
      record.updatedAt = message.createdAt;
    }
    if (!notify) return;
    if (!_messageEvents.isClosed) _messageEvents.add(message);
    if (!_conversationsChanged.isClosed) _conversationsChanged.add(null);
  }

  /// Message reçu d'un contact : compte comme non lu si la conversation
  /// n'est pas ouverte.
  void _receive(ChatMessage message) {
    _store(message);
    final record = _conversations[message.conversationId];
    if (record != null && _activeConversationId != record.id) {
      record.unread += 1;
      if (!_conversationsChanged.isClosed) _conversationsChanged.add(null);
    }
  }

  void setActiveConversation(String? conversationId) {
    _activeConversationId = conversationId;
    if (conversationId == 'conv-demo-mateo' && !_mateoVoiceSent) {
      _mateoVoiceSent = true;
      _later(const Duration(seconds: 5), _deliverMateoVoice);
    }
  }

  Future<void> markRead(String conversationId) async {
    final record = _conversations[conversationId];
    if (record == null || record.unread == 0) return;
    record.unread = 0;
    if (!_conversationsChanged.isClosed) _conversationsChanged.add(null);
  }

  Future<ChatMessage> sendText({
    required String conversationId,
    required String text,
    required String clientId,
    required Language language,
  }) async {
    await _wait();
    // Astuce de démonstration : « #echec » fait échouer le premier envoi.
    if (text.contains('#echec') && _failedOnce.add(clientId)) {
      throw AppFailure.network();
    }
    final record = _conversations[conversationId];
    if (record == null) {
      throw const AppFailure(FailureKind.notFound, 'Conversation introuvable.');
    }
    final message = TextMessage(
      id: _nextId('msg'),
      conversationId: conversationId,
      senderId: _myId,
      createdAt: _now(),
      delivery: MessageDelivery.sent,
      text: text,
      language: language,
      clientId: clientId,
    );
    _store(message);
    _scheduleReceipts(message.id, conversationId, record.contactId);
    _maybeReply(conversationId, record.contactId);
    return message;
  }

  Future<ChatMessage> sendVoice({
    required String conversationId,
    required RecordedVoiceNote note,
    required String clientId,
    required Language senderLanguage,
    required Language recipientLanguage,
  }) async {
    await _wait();
    final record = _conversations[conversationId];
    if (record == null) {
      throw const AppFailure(FailureKind.notFound, 'Conversation introuvable.');
    }
    final id = _nextId('msg');
    final message = VoiceMessage(
      id: id,
      conversationId: conversationId,
      senderId: _myId,
      createdAt: _now(),
      delivery: MessageDelivery.sent,
      clientId: clientId,
      note: VoiceNote(
        originalLanguage: senderLanguage,
        originalDuration: note.duration,
        peaks: note.peaks,
        peaksSimulated: note.simulated,
        stage: VoiceStage.transcribing,
        originalAudio: note.path != null
            ? AudioRef.local(note.path!)
            : AudioRef.simulated('demo/$id/original'),
      ),
    );
    _store(message);
    _scheduleReceipts(id, conversationId, record.contactId);
    _runVoicePipeline(
      conversationId: conversationId,
      messageId: id,
      translatedLanguage: recipientLanguage,
      translatedDuration: note.duration * 1.08,
      originalTranscript:
          '(Démo) Transcription simulée : l’enregistrement n’est pas analysé '
          'en mode démonstration.',
      translatedTranscript:
          '(Demo) Simulated translation: no real speech recognition runs in '
          'demonstration mode.',
    );
    return message;
  }

  void _scheduleReceipts(
    String messageId,
    String conversationId,
    String contactId,
  ) {
    _later(const Duration(milliseconds: 900), () {
      _setDelivery(conversationId, messageId, MessageDelivery.delivered);
    });
    if (_isOnline(contactId)) {
      _later(const Duration(milliseconds: 2300), () {
        _setDelivery(conversationId, messageId, MessageDelivery.read);
      });
    }
  }

  void _setDelivery(
    String conversationId,
    String messageId,
    MessageDelivery delivery,
  ) {
    final list = _messages[conversationId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    _store(list[index].withDelivery(delivery));
  }

  void _maybeReply(String conversationId, String contactId) {
    final replies = DemoSocialData.replies[contactId];
    if (replies == null || !_isOnline(contactId)) return;
    final budget = _replyBudget.putIfAbsent(conversationId, () => replies.length);
    if (budget <= 0) return;
    final reply = replies[replies.length - budget];
    _replyBudget[conversationId] = budget - 1;
    _later(const Duration(milliseconds: 4200), () {
      _receive(TextMessage(
        id: _nextId('msg'),
        conversationId: conversationId,
        senderId: contactId,
        createdAt: _now(),
        delivery: MessageDelivery.read,
        text: reply.text,
        language: reply.language,
        translatedText: reply.translation,
        translatedLanguage: reply.translation == null ? null : Language.fr,
      ));
    });
  }

  void _deliverMateoVoice() {
    const conversationId = 'conv-demo-mateo';
    final id = _nextId('msg');
    _receive(VoiceMessage(
      id: id,
      conversationId: conversationId,
      senderId: 'demo-mateo',
      createdAt: _now(),
      delivery: MessageDelivery.read,
      note: VoiceNote(
        originalLanguage: Language.es,
        originalDuration: const Duration(seconds: 14),
        peaks: DemoSocialData.peaks(31),
        peaksSimulated: true,
        stage: VoiceStage.transcribing,
        originalAudio: AudioRef.simulated('demo/$id/original'),
      ),
    ));
    _runVoicePipeline(
      conversationId: conversationId,
      messageId: id,
      translatedLanguage: Language.fr,
      translatedDuration: const Duration(seconds: 15),
      originalTranscript:
          'Acabo de salir de la reunión. Te llamo en cinco minutos y lo vemos '
          'con calma.',
      translatedTranscript:
          'Je sors de la réunion. Je t’appelle dans cinq minutes et on voit '
          'ça tranquillement.',
    );
  }

  /// Rejoue le traitement serveur d'une note : traduction, synthèse, puis
  /// disponibilité. [offset] décale le départ (notes déjà en cours au démarrage).
  void _runVoicePipeline({
    required String conversationId,
    required String messageId,
    required Language translatedLanguage,
    required Duration translatedDuration,
    required String originalTranscript,
    required String translatedTranscript,
    Duration offset = Duration.zero,
  }) {
    _later(offset + const Duration(milliseconds: 1300), () {
      _updateVoice(
        conversationId,
        messageId,
        (note) => note.copyWith(
          stage: VoiceStage.translating,
          originalTranscript: originalTranscript,
        ),
      );
    });
    _later(offset + const Duration(milliseconds: 2600), () {
      _updateVoice(
        conversationId,
        messageId,
        (note) => note.copyWith(
          stage: VoiceStage.synthesizing,
          translatedTranscript: translatedTranscript,
          translatedLanguage: translatedLanguage,
        ),
      );
    });
    _later(offset + const Duration(milliseconds: 4200), () {
      _updateVoice(
        conversationId,
        messageId,
        (note) => note.copyWith(
          stage: VoiceStage.available,
          translatedLanguage: translatedLanguage,
          translatedDuration: translatedDuration,
          translatedAudio: AudioRef.simulated('demo/$messageId/translated'),
        ),
      );
    });
  }

  void _updateVoice(
    String conversationId,
    String messageId,
    VoiceNote Function(VoiceNote note) change,
  ) {
    final list = _messages[conversationId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    final message = list[index];
    if (message is! VoiceMessage) return;
    _store(message.withNote(change(message.note)));
  }

  // ═══ Journal d'appels ═══════════════════════════════════════════════════
  Stream<void> get callLogChanged => _callLogChanged.stream;

  Future<List<CallLogEntry>> fetchCallLog() async {
    await _wait();
    return List<CallLogEntry>.of(_callLog)
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  void addCallLogEntry(CallLogEntry entry) {
    _callLog.add(entry);
    if (!_callLogChanged.isClosed) _callLogChanged.add(null);
  }

  // ═══ Données initiales ══════════════════════════════════════════════════
  void _seed() {
    _profiles[DemoSocialData.meId] = const UserProfile(
      id: DemoSocialData.meId,
      displayName: 'Léa Fontaine',
      username: 'lea',
      email: DemoSocialData.demoEmail,
      phone: DemoSocialData.demoPhone,
      language: Language.fr,
      voiceStatus: VoiceProfileStatus.ready,
      voiceProfileId: 'demo-voice-lea',
    );
    _credentials.add(_Credentials(
      userId: DemoSocialData.meId,
      password: DemoSocialData.demoPassword,
      email: DemoSocialData.demoEmail,
      phone: DemoSocialData.demoPhone,
    ));

    void conversation(String contactId, {int unread = 0}) {
      final record = _ConversationRecord(
        id: 'conv-$contactId',
        contactId: contactId,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        unread: unread,
      );
      _conversations[record.id] = record;
      _messages[record.id] = [];
    }

    conversation('demo-mateo', unread: 2);
    conversation('demo-hannah');
    conversation('demo-camille', unread: 1);
    conversation('demo-lucia', unread: 1);
    conversation('demo-diego');

    TextMessage text(
      String contactId,
      String id, {
      required bool mine,
      required Duration ago,
      required String body,
      required Language language,
      String? translated,
      Language translatedLanguage = Language.fr,
    }) {
      return TextMessage(
        id: 'seed-$id',
        conversationId: 'conv-$contactId',
        senderId: mine ? DemoSocialData.meId : contactId,
        createdAt: _now().subtract(ago),
        delivery: MessageDelivery.read,
        text: body,
        language: language,
        translatedText: translated,
        translatedLanguage: translated == null ? null : translatedLanguage,
      );
    }

    VoiceMessage voice(
      String contactId,
      String id, {
      required Duration ago,
      required Language from,
      required Duration duration,
      required int seed,
      VoiceStage stage = VoiceStage.available,
      Language? to,
      Duration? translatedDuration,
      String? transcript,
      String? translatedTranscript,
      String? failure,
    }) {
      final hasTranslation = stage == VoiceStage.available;
      return VoiceMessage(
        id: 'seed-$id',
        conversationId: 'conv-$contactId',
        senderId: contactId,
        createdAt: _now().subtract(ago),
        delivery: MessageDelivery.read,
        note: VoiceNote(
          originalLanguage: from,
          originalDuration: duration,
          peaks: DemoSocialData.peaks(seed),
          peaksSimulated: true,
          stage: stage,
          translatedLanguage: to,
          translatedDuration: hasTranslation ? translatedDuration : null,
          originalAudio: AudioRef.simulated('demo/seed-$id/original'),
          translatedAudio: hasTranslation
              ? AudioRef.simulated('demo/seed-$id/translated')
              : null,
          originalTranscript: transcript,
          translatedTranscript: translatedTranscript,
          failureMessage: failure,
        ),
      );
    }

    final seeds = <ChatMessage>[
      text('demo-mateo', 'm1',
          mine: false,
          ago: const Duration(days: 2, hours: 3),
          body: '¡Hola Léa! ¿Cómo va el proyecto?',
          language: Language.es,
          translated: 'Salut Léa ! Comment avance le projet ?'),
      text('demo-mateo', 'm2',
          mine: true,
          ago: const Duration(days: 2, hours: 2, minutes: 50),
          body: 'Salut Mateo ! Ça avance bien, je t’envoie le plan demain.',
          language: Language.fr),
      voice('demo-mateo', 'm3',
          ago: const Duration(days: 1, hours: 5),
          from: Language.es,
          duration: const Duration(seconds: 19),
          to: Language.fr,
          translatedDuration: const Duration(seconds: 20),
          seed: 3,
          transcript:
              'Perfecto, mañana tengo la mañana libre. Si quieres lo repasamos '
              'juntos por teléfono.',
          translatedTranscript:
              'Parfait, demain j’ai la matinée libre. Si tu veux, on le revoit '
              'ensemble au téléphone.'),
      text('demo-mateo', 'm4',
          mine: true,
          ago: const Duration(days: 1, hours: 4),
          body: 'Avec plaisir, 10 h ?',
          language: Language.fr),
      text('demo-mateo', 'm5',
          mine: false,
          ago: const Duration(minutes: 40),
          body: 'Perfecto, a las diez entonces.',
          language: Language.es,
          translated: 'Parfait, à dix heures alors.'),
      voice('demo-mateo', 'm6',
          ago: const Duration(minutes: 12),
          from: Language.es,
          duration: const Duration(seconds: 7),
          to: Language.fr,
          translatedDuration: const Duration(seconds: 8),
          seed: 5,
          transcript: '¡Y trae el café!',
          translatedTranscript: 'Et apporte le café !'),
      text('demo-hannah', 'h1',
          mine: false,
          ago: const Duration(days: 1, hours: 6),
          body: 'Hi Léa, did you get my notes from yesterday’s call?',
          language: Language.en,
          translated: 'Salut Léa, as-tu reçu mes notes de l’appel d’hier ?'),
      text('demo-hannah', 'h2',
          mine: true,
          ago: const Duration(days: 1, hours: 5, minutes: 40),
          body: 'Oui, merci Hannah, je les relis ce soir.',
          language: Language.fr),
      text('demo-camille', 'c1',
          mine: false,
          ago: const Duration(hours: 3),
          body: 'On se retrouve toujours demain pour la répét’ ?',
          language: Language.fr),
      text('demo-camille', 'c2',
          mine: true,
          ago: const Duration(hours: 2, minutes: 30),
          body: 'Oui, 18 h au studio.',
          language: Language.fr),
      text('demo-camille', 'c3',
          mine: false,
          ago: const Duration(minutes: 50),
          body: 'Parfait, j’apporte les partitions.',
          language: Language.fr),
      voice('demo-lucia', 'l1',
          ago: const Duration(minutes: 30),
          from: Language.es,
          duration: const Duration(seconds: 31),
          to: Language.fr,
          seed: 8,
          stage: VoiceStage.translating,
          transcript:
              'Hola Léa, te escribo por lo del viaje a Valencia. ¿Cuándo te '
              'viene mejor venir?'),
      voice('demo-diego', 'd1',
          ago: const Duration(days: 3),
          from: Language.es,
          duration: const Duration(seconds: 12),
          seed: 13,
          stage: VoiceStage.failed,
          failure: 'La synthèse vocale n’a pas abouti. L’original reste '
              'disponible à l’écoute.'),
    ];
    for (final message in seeds) {
      _store(message, notify: false);
    }

    // La note de Lucía est « en cours de traitement » au démarrage, puis
    // arrive à son terme au bout de quelques secondes.
    _runVoicePipeline(
      conversationId: 'conv-demo-lucia',
      messageId: 'seed-l1',
      translatedLanguage: Language.fr,
      translatedDuration: const Duration(seconds: 33),
      originalTranscript:
          'Hola Léa, te escribo por lo del viaje a Valencia. ¿Cuándo te viene '
          'mejor venir?',
      translatedTranscript:
          'Salut Léa, je t’écris à propos du voyage à Valence. Quand est-ce '
          'que ça t’arrange de venir ?',
      offset: const Duration(seconds: 8),
    );

    Contact contact(String id) => _contact(id)!;
    void call(
      String id,
      String contactId,
      CallDirection direction,
      Duration ago, {
      Duration? duration,
      bool translated = false,
    }) {
      _callLog.add(CallLogEntry(
        id: 'seed-call-$id',
        contact: contact(contactId),
        direction: direction,
        startedAt: _now().subtract(ago),
        duration: duration,
        translated: translated,
      ));
    }

    call('1', 'demo-hannah', CallDirection.incoming,
        const Duration(hours: 2),
        duration: const Duration(minutes: 4, seconds: 12), translated: true);
    call('2', 'demo-lucia', CallDirection.missed, const Duration(hours: 5));
    call('3', 'demo-mateo', CallDirection.outgoing,
        const Duration(days: 1, hours: 3),
        duration: const Duration(minutes: 12, seconds: 3), translated: true);
    call('4', 'demo-camille', CallDirection.outgoing,
        const Duration(days: 1, hours: 6),
        duration: const Duration(minutes: 2, seconds: 41));
    call('5', 'demo-diego', CallDirection.missed, const Duration(days: 2));
    call('6', 'demo-mateo', CallDirection.incoming, const Duration(days: 3),
        duration: const Duration(seconds: 45), translated: true);
    call('7', 'demo-hannah', CallDirection.outgoing, const Duration(days: 4),
        duration: const Duration(minutes: 7, seconds: 30), translated: true);
    call('8', 'demo-camille', CallDirection.incoming, const Duration(days: 6),
        duration: const Duration(minutes: 1, seconds: 58));
    call('9', 'demo-noah', CallDirection.missed, const Duration(days: 8));
  }

  void dispose() {
    _disposed = true;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    _sessions.close();
    _conversationsChanged.close();
    _messageEvents.close();
    _callLogChanged.close();
  }
}
