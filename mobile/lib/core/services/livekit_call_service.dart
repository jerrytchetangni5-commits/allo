import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart' as lk;

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/services/call_service.dart';

/// Identifiants d'accès à une salle LiveKit, délivrés par le backend.
///
/// Aucun secret ne vit dans l'application : le jeton est à durée limitée et
/// fabriqué côté serveur (le backend connaît la clé LiveKit, pas l'app).
class CallCredentials {
  const CallCredentials({
    required this.url,
    required this.token,
    required this.roomName,
  });

  final String url;
  final String token;
  final String roomName;
}

/// Fournit les identifiants d'une salle pour un appel donné.
typedef CallTokenProvider = Future<CallCredentials> Function(String callId);

/// Récupère les identifiants auprès du relais FastAPI.
///
/// Le backend expose `POST /calls/{id}/token`, qui répond
/// `{"livekit": {"url", "token", "room_name"}}`. Le JWT de l'utilisateur est
/// fourni par l'application (Supabase Auth) : il n'est jamais stocké ici.
class BackendCallTokenProvider {
  BackendCallTokenProvider({
    required this.baseUrl,
    required this.authToken,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final Future<String?> Function() authToken;
  final Duration timeout;
  final http.Client _client;

  Future<CallCredentials> call(String callId) async {
    final jwt = await authToken();
    if (jwt == null || jwt.isEmpty) {
      throw StateError('Utilisateur non connecté : aucun jeton à envoyer.');
    }

    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}/calls/$callId/token');
    final reponse = await _client
        .post(uri, headers: {'Authorization': 'Bearer $jwt'})
        .timeout(timeout);

    if (reponse.statusCode >= 400) {
      throw StateError(
        'Jeton refusé par le relais (${reponse.statusCode}) : ${reponse.body}',
      );
    }

    final donnees = jsonDecode(reponse.body) as Map<String, dynamic>;
    final livekit = donnees['livekit'] as Map<String, dynamic>?;
    if (livekit == null) {
      throw StateError('Réponse du relais sans bloc « livekit ».');
    }

    return CallCredentials(
      url: livekit['url'] as String,
      token: livekit['token'] as String,
      roomName: livekit['room_name'] as String? ?? '',
    );
  }
}

/// Niveaux audio d'une piste, échantillonnés depuis le SDK.
class _PolledLevels implements AudioLevelSource {
  _PolledLevels(this._lecture, {Duration interval = const Duration(milliseconds: 80)})
      : _controller = StreamController<double>.broadcast() {
    _timer = Timer.periodic(interval, (_) {
      if (!_controller.isClosed) _controller.add(_lecture());
    });
  }

  final double Function() _lecture;
  final StreamController<double> _controller;
  Timer? _timer;

  @override
  Stream<double> get levels => _controller.stream;

  @override
  bool get isSimulated => false;

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    stop();
    if (!_controller.isClosed) _controller.close();
  }
}

/// Appel réel : salle LiveKit, micro publié, piste traduite écoutée.
///
/// Ce que ce service fait : se connecter, publier le micro, activer la sortie
/// audio (nécessaire sur mobile), couper/rétablir le micro, envoyer les commandes
/// de traduction à l'agent par le canal de données, raccrocher proprement.
///
/// Ce qu'il ne peut pas faire seul : obtenir un jeton. Celui-ci vient du relais
/// (`BackendCallTokenProvider`), donc l'appel réel exige **un utilisateur connecté
/// et un backend joignable**. Sans ces deux préalables, il échoue avec un message
/// explicite plutôt que de simuler un appel.
class LiveKitCallService implements CallService {
  LiveKitCallService({
    required CallTokenProvider tokenProvider,
    Duration ringTimeout = const Duration(seconds: 45),
  })  : _tokenProvider = tokenProvider,
        _ringTimeout = ringTimeout;

  final CallTokenProvider _tokenProvider;
  final Duration _ringTimeout;

  final StreamController<IncomingCall> _incoming =
      StreamController<IncomingCall>.broadcast();
  final StreamController<CallSnapshot> _snapshots =
      StreamController<CallSnapshot>.broadcast();

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  Timer? _clock;
  _PolledLevels? _micLevels;
  _PolledLevels? _remoteLevels;
  CallSnapshot _current = const CallSnapshot();

  @override
  bool get isSimulated => false;

  @override
  Stream<IncomingCall> get incomingCalls => _incoming.stream;

  @override
  Stream<CallSnapshot> get snapshots => _snapshots.stream;

  @override
  CallSnapshot get current => _current;

  @override
  AudioLevelSource get originalLevels =>
      _remoteLevels ??= _PolledLevels(_niveauMicroDistant);

  @override
  AudioLevelSource get translatedLevels =>
      _micLevels ??= _PolledLevels(_niveauPisteTraduite);

  double _niveauMicroDistant() => _room?.localParticipant?.audioLevel ?? 0;

  /// Niveau de la voix traduite : celui du participant distant qui publie.
  ///
  /// Le SDK expose `audioLevel` sur le **participant**, pas sur la publication.
  /// On privilégie le worker de traduction (identité qui contient « translat »),
  /// sinon on prend le maximum des participants distants.
  double _niveauPisteTraduite() {
    final room = _room;
    if (room == null) return 0;

    double? niveauWorker;
    var maximum = 0.0;
    for (final participant in room.remoteParticipants.values) {
      final niveau = participant.audioLevel;
      if (niveau > maximum) maximum = niveau;
      final identite = participant.identity.toLowerCase();
      if (identite.contains('translat') || identite.contains('agent')) {
        if (niveauWorker == null || niveau > niveauWorker) niveauWorker = niveau;
      }
    }
    return niveauWorker ?? maximum;
  }

  void _emettre(CallSnapshot snapshot) {
    _current = snapshot;
    if (!_snapshots.isClosed) _snapshots.add(snapshot);
  }

  // ------------------------------------------------------------ réception

  @override
  Future<void> handleIncomingEvent(IncomingCall call) async {
    if (_current.isLive) return; // un second appel n'interrompt pas le premier
    _emettre(_current.copyWith(call: call, phase: CallPhase.ringing));
    if (!_incoming.isClosed) _incoming.add(call);

    // Sonnerie sans réponse : on abandonne l'appel.
    _clock?.cancel();
    _clock = Timer(_ringTimeout, () {
      if (_current.phase == CallPhase.ringing) {
        unawaited(declineCall(call));
      }
    });
  }

  @override
  Future<void> acceptCall(IncomingCall call, {required bool withTranslation}) async {
    _clock?.cancel();
    _emettre(_current.copyWith(
      call: call,
      phase: CallPhase.connecting,
      stage: PipelineStage.connecting,
      translationEnabled: withTranslation,
      targetLanguage: call.targetLanguage,
    ));

    try {
      final credentials = await _tokenProvider(call.id);
      final room = lk.Room();
      _room = room;

      _listener = room.createListener()
        ..on<lk.RoomDisconnectedEvent>((_) {
          _emettre(_current.copyWith(phase: CallPhase.ended));
        })
        ..on<lk.ParticipantDisconnectedEvent>((_) {
          _emettre(_current.copyWith(phase: CallPhase.ended));
        })
        ..on<lk.TrackSubscribedEvent>((event) {
          // Une piste audio distante arrive (typiquement la voix traduite publiée
          // par le worker) : on s'assure que la sortie audio est active.
          if (event.track is lk.RemoteAudioTrack) {
            unawaited(room.startAudio());
            _emettre(_current.copyWith(stage: PipelineStage.speakingClone));
          }
        })
        ..on<lk.TrackUnsubscribedEvent>((_) {
          _emettre(_current.copyWith(stage: PipelineStage.listening));
        });

      await room.connect(credentials.url, credentials.token);
      await room.localParticipant?.setMicrophoneEnabled(!_current.micMuted);
      // Obligatoire sur mobile : sans cela, aucune piste distante n'est audible.
      await room.startAudio();

      _emettre(_current.copyWith(
        phase: CallPhase.connected,
        stage: PipelineStage.listening,
      ));
      await _envoyerCommande({
        'type': 'translation',
        'enabled': withTranslation,
        'target_language': call.targetLanguage.code,
      });
    } catch (erreur) {
      await hangUp();
      _emettre(_current.copyWith(phase: CallPhase.ended));
      rethrow;
    }
  }

  @override
  Future<void> declineCall(IncomingCall call) async {
    await hangUp();
  }

  // ------------------------------------------------------------ commandes

  @override
  Future<void> setMicrophoneMuted(bool muted) async {
    await _room?.localParticipant?.setMicrophoneEnabled(!muted);
    _emettre(_current.copyWith(micMuted: muted));
  }

  @override
  Future<void> setTranslationEnabled(bool enabled) async {
    _emettre(_current.copyWith(translationEnabled: enabled));
    await _envoyerCommande({'type': 'translation', 'enabled': enabled});
  }

  @override
  Future<void> setTargetLanguage(Language language) async {
    _emettre(_current.copyWith(targetLanguage: language));
    await _envoyerCommande({
      'type': 'translation',
      'enabled': _current.translationEnabled,
      'target_language': language.code,
    });
  }

  @override
  Future<void> setSpeakerEnabled(bool enabled) async {
    // Le routage écouteur/haut-parleur est une affaire de plateforme audio
    // (AudioManager natif) : on mémorise l'intention, l'agent média décide.
    _emettre(_current.copyWith(speakerOn: enabled));
  }

  /// Envoie une commande à l'agent qui traduit, par le canal de données LiveKit.
  Future<void> _envoyerCommande(Map<String, Object?> message) async {
    final participant = _room?.localParticipant;
    if (participant == null) return;
    try {
      await participant.publishData(
        utf8.encode(jsonEncode(message)),
        reliable: true,
        topic: 'allo.commands',
      );
    } catch (_) {
      // L'agent peut ne pas être encore présent : la commande sera renvoyée au
      // prochain changement, cela ne doit pas faire échouer l'appel.
    }
  }

  // ------------------------------------------------------------ sortie

  @override
  Future<void> hangUp() async {
    _clock?.cancel();
    _clock = null;
    await _listener?.dispose();
    _listener = null;
    final room = _room;
    _room = null;
    try {
      await room?.disconnect();
      await room?.dispose();
    } catch (_) {
      // Une salle déjà fermée ne doit pas empêcher le retour à l'accueil.
    }
    _emettre(_current.copyWith(phase: CallPhase.ended));
  }

  @override
  void dispose() {
    _clock?.cancel();
    _micLevels?.dispose();
    _remoteLevels?.dispose();
    unawaited(_listener?.dispose());
    unawaited(_room?.disconnect());
    unawaited(_room?.dispose());
    unawaited(_incoming.close());
    unawaited(_snapshots.close());
  }
}
