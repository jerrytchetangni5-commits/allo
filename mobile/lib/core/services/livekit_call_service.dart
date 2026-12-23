import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/services/calls_api.dart';

/// Identifiants d'accès à une salle LiveKit.
///
/// Aucun secret ne vit dans l'application : le jeton est à durée limitée et
/// fabriqué côté serveur (le backend connaît la clé LiveKit, pas l'app). En
/// développement, il vient de `scripts/dev-tokens.py`.
@immutable
class CallCredentials {
  const CallCredentials({
    required this.url,
    required this.token,
    required this.roomName,
  });

  final String url;
  final String token;
  final String roomName;

  bool get isValid => url.trim().isNotEmpty && token.trim().isNotEmpty;
}

/// Niveaux d'une piste lus par sondage : le SDK expose `audioLevel` (0–1) mis
/// à jour par les messages « orateur actif » du serveur.
class _PolledLevels implements AudioLevelSource {
  _PolledLevels(
    this._read, {
    Duration interval = const Duration(milliseconds: 80),
  }) : _controller = StreamController<double>.broadcast() {
    _timer = Timer.periodic(interval, (_) {
      if (_controller.isClosed) return;
      _controller.add(_read().clamp(0.0, 1.0));
    });
  }

  final double Function() _read;
  final StreamController<double> _controller;
  Timer? _timer;

  @override
  Stream<double> get levels => _controller.stream;

  @override
  bool get isSimulated => false;

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    if (!_controller.isClosed) _controller.close();
  }
}

/// Appel réel : salle LiveKit, micro publié, piste traduite écoutée.
///
/// Ce que ce service fait : se connecter à la salle de l'appel, publier le
/// micro, jouer la voix de l'interlocuteur — ou, si la traduction est active,
/// la piste « translated » publiée par l'agent — couper/rétablir le micro,
/// basculer haut-parleur, raccrocher proprement.
///
/// Ce qu'il ne fait pas seul : obtenir un jeton. Celui-ci vient du backend
/// (`POST /calls` / `POST /calls/{id}/token`) ou, en développement, de
/// `scripts/dev-tokens.py`. Sans jeton valide, l'appel échoue avec un message
/// explicite plutôt que de simuler un appel.
///
/// Limite connue : la direction de traduction (fr → en, …) est fixée au
/// lancement de l'agent (`python -m allo_agent dev --from fr --to en`). Il n'y
/// a pas encore de canal de commande permettant de la changer en cours
/// d'appel : `setTargetLanguage` est donc mémorisé pour l'interface, sans effet
/// sur l'audio.
class LiveKitCallService implements CallService {
  LiveKitCallService({
    this.credentials,
    this.callsApi,
    this.connectTimeout = const Duration(seconds: 20),
  });

  /// Acces fixe (essai local avec un jeton fourni a la compilation).
  final CallCredentials? credentials;

  /// Client des routes d'appel du backend : il fournit l'acces LiveKit de
  /// chaque appel et previent l'interlocuteur. Sans lui, [credentials] est
  /// obligatoire.
  final CallsApi? callsApi;

  final Duration connectTimeout;

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;

  final StreamController<CallSnapshot> _snapshots =
      StreamController<CallSnapshot>.broadcast();
  final StreamController<IncomingCall> _incoming =
      StreamController<IncomingCall>.broadcast();
  late final _PolledLevels _originalLevels = _PolledLevels(_originalLevel);
  late final _PolledLevels _translatedLevels = _PolledLevels(_translatedLevel);

  CallSnapshot _state = const CallSnapshot();
  Timer? _ticker;
  final Stopwatch _clock = Stopwatch();

  /// Acces impose par un appel sortant (la salle vient d'etre creee).
  CallCredentials? _accesImpose;

  /// Publication « voix d'origine » de l'interlocuteur.
  lk.RemoteTrackPublication? _originalPublication;

  /// Publication « voix traduite » de l'agent.
  lk.RemoteTrackPublication? _translatedPublication;

  lk.RemoteParticipant? _originalSpeaker;
  lk.RemoteParticipant? _translator;

  bool get _connected => _room?.connectionState == lk.ConnectionState.connected;

  @override
  bool get isSimulated => false;

  @override
  Stream<IncomingCall> get incomingCalls => _incoming.stream;

  @override
  Stream<CallSnapshot> get snapshots => _snapshots.stream;

  @override
  CallSnapshot get current => _state;

  @override
  AudioLevelSource get originalLevels => _originalLevels;

  @override
  AudioLevelSource get translatedLevels => _translatedLevels;

  void _emit(CallSnapshot snapshot) {
    _state = snapshot;
    if (!_snapshots.isClosed) _snapshots.add(snapshot);
  }

  // --- Entrant ------------------------------------------------------------

  /// Un appel entrant arrive par notification (ou par le raccourci de
  /// développement) : on le publie tel quel, sans le simuler.
  @override
  Future<void> handleIncomingEvent(IncomingCall call) async {
    _emit(CallSnapshot(
      call: call,
      phase: CallPhase.ringing,
      stage: PipelineStage.connecting,
      targetLanguage: call.targetLanguage,
      translationEnabled: call.translationReady,
    ));
    if (!_incoming.isClosed) _incoming.add(call);
  }

  @override
  Future<void> declineCall(IncomingCall call) async {
    try {
      await callsApi?.updateStatus(call.id, SupabaseSchema.callStatusDeclined);
    } catch (error) {
      debugPrint('Allo : refus non transmis ($error).');
    }
    await _teardown(emitEnded: true);
  }

  // --- Connexion ----------------------------------------------------------

  @override
  Future<void> acceptCall(
    IncomingCall call, {
    required bool withTranslation,
  }) async {
    _emit(_state.copyWith(
      call: call,
      phase: CallPhase.connecting,
      stage: PipelineStage.connecting,
      translationEnabled: withTranslation,
      targetLanguage: call.targetLanguage,
      elapsed: Duration.zero,
    ));

    final acces = await _accesPour(call);
    if (!acces.isValid) {
      throw StateError(
        'Aucun acces LiveKit : renseignez ALLO_API_URL (service d’appel) ou '
        'ALLO_LIVEKIT_URL + ALLO_LIVEKIT_TOKEN pour un essai local.',
      );
    }

    final room = lk.Room(
      roomOptions: const lk.RoomOptions(
        adaptiveStream: true,
        dynacast: true,
      ),
    );
    _room = room;
    _listener = _bindEvents(room);

    try {
      await room
          .connect(
            acces.url,
            acces.token,
            connectOptions: const lk.ConnectOptions(autoSubscribe: true),
          )
          .timeout(connectTimeout);
      await room.localParticipant?.setMicrophoneEnabled(true);
    } catch (error) {
      debugPrint('Allo : connexion LiveKit impossible ($error).');
      await _teardown(emitIdle: true);
      rethrow;
    }

    // Le haut-parleur est le défaut attendu d'un appel vocal sur mobile.
    await _applySpeaker(true);
    _clock
      ..reset()
      ..start();
    _startTicker();
    _emit(_state.copyWith(
      phase: CallPhase.connected,
      stage: PipelineStage.listening,
      speakerOn: true,
    ));
    unawaited(_applyRouting());
  }

  /// Acces LiveKit de l'appel : fourni par le service d'appel (appel reel entre
  /// deux appareils) ou fixe (essai local avec jeton pre-genere).
  Future<CallCredentials> _accesPour(IncomingCall call) async {
    final impose = _accesImpose;
    if (impose != null) {
      _accesImpose = null;
      return impose;
    }
    final api = callsApi;
    if (api == null) {
      return credentials ??
          const CallCredentials(url: '', token: '', roomName: '');
    }
    final acces = await api.acceptCall(call.id);
    return CallCredentials(
      url: acces.url,
      token: acces.token,
      roomName: acces.roomName,
    );
  }

  /// Appel demande par le module social : meme chemin que [startCall].
  @override
  Future<void> placeCall(CallRequest request) => startCall(
        CallParty(
          id: request.contactId,
          name: request.contactName,
          subtitle: request.contactSubtitle,
          language: request.contactLanguage,
        ),
        withTranslation: true,
        target: request.myLanguage,
      );

  /// Appel sortant : demande la salle au service d'appel, previent
  /// l'interlocuteur (son telephone sonne), puis rejoint la salle.
  @override
  Future<void> startCall(
    CallParty peer, {
    required bool withTranslation,
    Language? target,
  }) async {
    final api = callsApi;
    if (api == null) {
      throw StateError(
        'Appel sortant impossible : aucun service d’appel configure '
        '(ALLO_API_URL).',
      );
    }
    final targetLanguage = target ?? Language.fr;
    final appel = await api.startCall(
      receiverId: peer.id,
      translationRequested: withTranslation,
      sourceLanguage: peer.language,
      targetLanguage: targetLanguage,
    );
    final appelEntrant = IncomingCall(
      id: appel.callId,
      caller: peer,
      targetLanguage: targetLanguage,
      translationReady: withTranslation,
    );
    // A partir d'ici, l'appel se deroule comme un appel accepte : meme
    // salle, meme publication du micro, meme choix de piste ecoutee.
    await _rejoindre(appelEntrant, appel.access);
  }

  Future<void> _rejoindre(IncomingCall call, CallAccess acces) async {
    _accesImpose = CallCredentials(
      url: acces.url,
      token: acces.token,
      roomName: acces.roomName,
    );
    try {
      await acceptCall(call, withTranslation: call.translationReady);
    } finally {
      _accesImpose = null;
    }
  }

  lk.EventsListener<lk.RoomEvent> _bindEvents(lk.Room room) {
    return room.createListener()
      ..on<lk.RoomConnectedEvent>((_) {
        _emit(_state.copyWith(phase: CallPhase.connected));
      })
      ..on<lk.RoomReconnectingEvent>((_) {
        _emit(_state.copyWith(phase: CallPhase.reconnecting));
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        _emit(_state.copyWith(phase: CallPhase.connected));
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        unawaited(_teardown(emitEnded: true));
      })
      ..on<lk.TrackSubscribedEvent>(_onTrackSubscribed)
      ..on<lk.TrackUnsubscribedEvent>(_onTrackUnsubscribed)
      ..on<lk.ParticipantDisconnectedEvent>((_) => unawaited(_applyRouting()))
      ..on<lk.ActiveSpeakersChangedEvent>((_) => _refreshStage())
      ..on<lk.DataReceivedEvent>(_onDataReceived);
  }

  void _onTrackSubscribed(lk.TrackSubscribedEvent event) {
    final track = event.track;
    if (track is! lk.RemoteAudioTrack) return;

    final nom = event.publication.name.toLowerCase();
    final identite = event.participant.identity.toLowerCase();
    final moi = (_room?.localParticipant?.identity ?? '').toLowerCase();
    final deLAgent = identite.contains('translator');

    // L'agent publie une piste par locuteur : « traduit-<identité> » porte les
    // mots de ce locuteur dans ma langue, avec sa voix. La mienne est donc
    // celle qui porte l'identité de l'AUTRE participant. La voix d'origine
    // n'est jamais écoutée : on entend directement la traduction.
    final maPisteTraduite = deLAgent &&
        (nom == 'translated' ||
            (nom.startsWith('traduit') && !nom.endsWith('-$moi')));

    debugPrint(
      'Allo : piste audio reçue de ${event.participant.identity} '
      '(${event.publication.name}) — '
      '${maPisteTraduite ? 'traduite, pour moi' : 'ignorée (voix d’origine)'}',
    );

    if (maPisteTraduite) {
      _translatedPublication = event.publication;
      _translator = event.participant;
    } else if (!deLAgent) {
      _originalPublication = event.publication;
      _originalSpeaker = event.participant;
    } else {
      // Piste traduite destinée à l'autre participant : on ne l'écoute pas.
      unawaited(event.publication.unsubscribe());
      return;
    }
    // Les pistes audio distantes sont rendues automatiquement par le SDK :
    // il suffit de choisir celles qu'on garde (voir _applyRouting).
    unawaited(_applyRouting());
    _refreshStage();
  }

  /// Transcription en direct : l'agent envoie, pour chaque réplique, le texte
  /// d'origine et sa traduction. Affichage seulement, rien n'est conservé.
  void _onDataReceived(lk.DataReceivedEvent event) {
    if (event.topic != null && event.topic != 'allo-transcript') return;
    try {
      final brut = utf8.decode(event.data);
      final charge = jsonDecode(brut) as Map<String, dynamic>;
      if (charge['type'] != 'transcript') return;
      final original = (charge['original'] as String? ?? '').trim();
      final traduction = (charge['traduction'] as String? ?? '').trim();
      if (original.isEmpty && traduction.isEmpty) return;
      final locuteur = charge['de'] as String? ?? event.participantIdentity;
      final moi = _room?.localParticipant?.identity ?? '';
      _emit(_state.plus(
        TranscriptLine(
          speaker: locuteur,
          language: charge['langue'] as String? ?? '',
          original: original,
          translation: traduction,
          isMine: locuteur == moi,
        ),
      ));
    } catch (error) {
      debugPrint('Allo : transcription illisible ($error).');
    }
  }

  void _onTrackUnsubscribed(lk.TrackUnsubscribedEvent event) {
    if (event.publication == _translatedPublication) {
      _translatedPublication = null;
      _translator = null;
    }
    if (event.publication == _originalPublication) {
      _originalPublication = null;
      _originalSpeaker = null;
    }
    _refreshStage();
  }

  /// On n'écoute qu'une voix à la fois : la version traduite quand la
  /// traduction est active, sinon la voix d'origine. Écouter les deux
  /// superposerait deux personnes qui ne se ressemblent pas.
  Future<void> _applyRouting() async {
    final publiee = _originalPublication;
    final traduite = _translatedPublication;
    final veutTraduction = _state.translationEnabled && traduite != null;

    // Une seule voix à la fois, et un seul geste par piste : désabonner puis
    // réabonner la même piste laissait l'appel muet en plein milieu (le
    // serveur recevait les deux demandes en concurrence).
    try {
      if (veutTraduction) {
        if (!traduite.subscribed) {
          debugPrint('Allo : abonnement à la voix traduite.');
          await traduite.subscribe();
        }
        if (publiee != null && publiee.subscribed) {
          debugPrint('Allo : voix d’origine coupée (traduction active).');
          await publiee.unsubscribe();
        }
      } else {
        if (publiee != null && !publiee.subscribed) {
          debugPrint('Allo : abonnement à la voix d’origine.');
          await publiee.subscribe();
        }
        if (traduite != null && traduite.subscribed) {
          debugPrint('Allo : voix traduite coupée.');
          await traduite.unsubscribe();
        }
      }
    } catch (error) {
      debugPrint('Allo : choix de la piste écoutée impossible ($error).');
    }
  }

  /// Suit ce qui s'entend réellement pour l'étape affichée.
  void _refreshStage() {
    if (_state.phase != CallPhase.connected) return;
    final translatedLevel = _translator?.audioLevel ?? 0;
    final originalLevel = _originalSpeaker?.audioLevel ?? 0;
    final stage = translatedLevel > 0.04
        ? PipelineStage.speakingClone
        : originalLevel > 0.04
            ? (_state.translationEnabled
                ? PipelineStage.transcribing
                : PipelineStage.originalAudio)
            : PipelineStage.listening;
    if (stage != _state.stage) _emit(_state.copyWith(stage: stage));
  }

  // --- Commandes ----------------------------------------------------------

  @override
  Future<void> setMicrophoneMuted(bool muted) async {
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(!muted);
    } catch (error) {
      debugPrint('Allo : micro non modifié ($error).');
    }
    _emit(_state.copyWith(micMuted: muted));
  }

  @override
  Future<void> setTranslationEnabled(bool enabled) async {
    _emit(_state.copyWith(translationEnabled: enabled));
    unawaited(_applyRouting());
    _refreshStage();
  }

  @override
  Future<void> setSpeakerEnabled(bool enabled) async {
    _emit(_state.copyWith(speakerOn: enabled));
    await _applySpeaker(enabled);
  }

  Future<void> _applySpeaker(bool enabled) async {
    try {
      await lk.Hardware.instance.setSpeakerphoneOn(enabled);
    } catch (error) {
      debugPrint('Allo : routage audio non appliqué ($error).');
    }
  }

  @override
  Future<void> setTargetLanguage(Language language) async {
    // Sans canal de commande vers l'agent, la direction de traduction ne peut
    // pas changer ici : on garde la demande pour l'interface et on le dit.
    debugPrint(
      'Allo : langue demandée ${language.code} — la direction reste celle du '
      'lancement de l’agent.',
    );
    _emit(_state.copyWith(targetLanguage: language));
  }

  @override
  Future<void> hangUp() async {
    final appel = _state.call;
    if (appel != null &&
        _state.phase != CallPhase.idle &&
        _state.phase != CallPhase.ended) {
      try {
        final statut = _connected
            ? SupabaseSchema.callStatusEnded
            : SupabaseSchema.callStatusMissed;
        await callsApi?.updateStatus(appel.id, statut);
      } catch (error) {
        debugPrint('Allo : fin d’appel non transmise ($error).');
      }
    }
    await _teardown(emitEnded: true);
  }

  // --- Cycle de vie -------------------------------------------------------

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_connected) return;
      _emit(_state.copyWith(elapsed: _clock.elapsed));
    });
  }

  Future<void> _teardown({
    bool emitEnded = false,
    bool emitIdle = false,
  }) async {
    _ticker?.cancel();
    _ticker = null;
    _clock
      ..stop()
      ..reset();
    _originalPublication = null;
    _translatedPublication = null;
    _originalSpeaker = null;
    _translator = null;

    final room = _room;
    _room = null;
    await _listener?.dispose();
    _listener = null;
    if (room != null) {
      try {
        await room.disconnect();
      } catch (_) {
        // Salle déjà fermée : rien à faire.
      }
      await room.dispose();
    }

    if (emitEnded) {
      _emit(_state.copyWith(
          phase: CallPhase.ended, stage: PipelineStage.listening));
    } else if (emitIdle) {
      _emit(_state.copyWith(phase: CallPhase.idle));
    }
  }

  double _originalLevel() {
    if (_state.translationEnabled) {
      // Traduction active : le micro d'origine n'est pas écouté, mais son
      // niveau reste utile pour montrer que l'interlocuteur parle.
      return _originalSpeaker?.audioLevel ?? 0;
    }
    return _originalSpeaker?.audioLevel ?? 0;
  }

  double _translatedLevel() => _translator?.audioLevel ?? 0;

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    unawaited(_listener?.dispose() ?? Future<void>.value());
    _listener = null;
    final room = _room;
    _room = null;
    if (room != null) unawaited(room.dispose());
    _originalLevels.dispose();
    _translatedLevels.dispose();
    if (!_snapshots.isClosed) _snapshots.close();
    if (!_incoming.isClosed) _incoming.close();
  }
}
