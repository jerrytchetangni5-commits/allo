import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';

/// Session d'un utilisateur sur le service de signalisation.
class CallSession {
  const CallSession({required this.id, required this.nom, required this.cle});

  final String id;
  final String nom;

  /// Cle de session : elle identifie l'utilisateur aupres du backend.
  final String cle;
}

/// Correspondant visible dans la liste des personnes en ligne.
class Peer {
  const Peer({required this.id, required this.nom, required this.enLigne});

  final String id;
  final String nom;
  final bool enLigne;
}

/// Acces LiveKit d'un participant, delivre par le backend au bon moment.
class LiveKitAccess {
  const LiveKitAccess({
    required this.url,
    required this.jeton,
    required this.salle,
  });

  final String url;
  final String jeton;
  final String salle;
}

/// Evenement pousse par le backend sur la socket de l'utilisateur.
class SignalingEvent {
  const SignalingEvent(this.type, this.data);

  final String type;
  final Map<String, dynamic> data;

  /// Appel entrant : la charge complete de l'appel, ou null si autre evenement.
  Map<String, dynamic>? get appel =>
      data['appel'] is Map ? data['appel'] as Map<String, dynamic> : null;
}

/// Client de la signalisation d'appel (`/dev/*` du backend FastAPI).
///
/// Il ne transporte aucun son : il sert uniquement a savoir qui est en ligne,
/// a faire sonner l'autre telephone et a echanger les acces LiveKit. Le son
/// passe ensuite par LiveKit, entre les deux participants.
class SignalingClient {
  SignalingClient({
    required this.baseUrl,
    this.timeout = const Duration(seconds: 10),
  });

  final String baseUrl;
  final Duration timeout;

  CallSession? _session;
  WebSocket? _socket;
  Timer? _retry;
  Timer? _keepAlive;
  bool _closing = false;
  final StreamController<SignalingEvent> _events =
      StreamController<SignalingEvent>.broadcast();

  CallSession? get session => _session;
  bool get isConnected => _socket != null;
  Stream<SignalingEvent> get events => _events.stream;

  Uri _uri(String chemin) =>
      Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$chemin');

  Future<Map<String, dynamic>> _post(
    String chemin,
    Map<String, dynamic> corps,
  ) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final requete = await client.postUrl(_uri(chemin));
      requete.headers.contentType = ContentType.json;
      final cle = _session?.cle;
      if (cle != null) requete.headers.set('Authorization', 'Bearer $cle');
      requete.write(jsonEncode(corps));
      final reponse = await requete.close().timeout(timeout);
      final texte = await reponse.transform(utf8.decoder).join();
      if (reponse.statusCode >= 400) {
        throw StateError('Le service d’appel a refusé ($chemin) : $texte');
      }
      return jsonDecode(texte) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _get(String chemin) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final requete = await client.getUrl(_uri(chemin));
      final cle = _session?.cle;
      if (cle != null) requete.headers.set('Authorization', 'Bearer $cle');
      final reponse = await requete.close().timeout(timeout);
      final texte = await reponse.transform(utf8.decoder).join();
      if (reponse.statusCode >= 400) {
        throw StateError('Le service d’appel a refusé ($chemin) : $texte');
      }
      return jsonDecode(texte) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  /// Cree le profil vocal clone a partir de l'enregistrement d'inscription.
  ///
  /// Le moteur de synthese garde la voix, le backend ne recoit que l'audio de
  /// reference et sa transcription ; rien n'est conserve de notre cote.
  Future<String> createVoiceProfile({
    required String nom,
    required String texte,
    required String langue,
    required String cheminAudio,
  }) async {
    final octets = await File(cheminAudio).readAsBytes();
    if (octets.isEmpty) {
      throw StateError('Enregistrement vide : aucun profil vocal possible.');
    }
    final fin_de_ligne = String.fromCharCodes(const [13, 10]); // CRLF
    final frontiere = '----allo${DateTime.now().microsecondsSinceEpoch}';
    final corps = BytesBuilder();
    void champ(String cle, String valeur) {
      corps.add(utf8.encode(
        '--$frontiere$fin_de_ligne'
        'Content-Disposition: form-data; name="$cle"$fin_de_ligne$fin_de_ligne'
        '$valeur$fin_de_ligne',
      ));
    }

    champ('nom', nom);
    champ('texte', texte);
    champ('langue', langue);
    corps.add(utf8.encode(
      '--$frontiere$fin_de_ligne'
      'Content-Disposition: form-data; name="audio"; filename="voix.wav"'
      '${fin_de_ligne}Content-Type: audio/wav$fin_de_ligne$fin_de_ligne',
    ));
    corps.add(octets);
    corps.add(utf8.encode('$fin_de_ligne--$frontiere--$fin_de_ligne'));

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final requete = await client.postUrl(_uri('/dev/voice-profile'));
      requete.headers
          .set('Content-Type', 'multipart/form-data; boundary=$frontiere');
      requete.add(corps.takeBytes());
      final reponse = await requete.close().timeout(const Duration(minutes: 3));
      final texteReponse = await reponse.transform(utf8.decoder).join();
      if (reponse.statusCode >= 400) {
        throw StateError('Profil vocal refuse : $texteReponse');
      }
      final donnees = jsonDecode(texteReponse) as Map<String, dynamic>;
      return donnees['profil'] as String? ?? '';
    } finally {
      client.close(force: true);
    }
  }

  /// Cree (ou retrouve) la session du nom saisi, puis ouvre la file
  /// d'evenements pour pouvoir sonner quand on vous appelle.
  Future<CallSession> connect(String nom, {String? langue, String? profil}) async {
    final donnees = await _post('/dev/register', {
      'nom': nom,
      if (langue != null) 'langue': langue,
      if (profil != null && profil.isNotEmpty) 'profil': profil,
    });
    _session = CallSession(
      id: donnees['user_id'] as String,
      nom: donnees['nom'] as String,
      cle: donnees['cle'] as String,
    );
    _closing = false;
    await _openSocket();
    return _session!;
  }

  Future<void> _openSocket() async {
    final cle = _session?.cle;
    if (cle == null || _closing) return;
    await _socket?.close();
    _socket = null;
    try {
      final url = _uri('/dev/ws').replace(scheme: baseUrl.startsWith('https') ? 'wss' : 'ws');
      final socket = await WebSocket.connect(
        url.replace(queryParameters: {'cle': cle}).toString(),
      ).timeout(timeout);
      _socket = socket;
      debugPrint('Allo : file d’événements ouverte');
      // Un ping régulier garde la connexion vivante (Android endort les
      // sockets inactives) et révèle vite une liaison morte.
      _keepAlive?.cancel();
      _keepAlive = Timer.periodic(const Duration(seconds: 20), (_) {
        try {
          socket.add('ping');
        } catch (_) {
          _scheduleReconnect();
        }
      });
      socket.listen(
        (message) {
          try {
            final data = jsonDecode(message as String) as Map<String, dynamic>;
            final type = (data['type'] as String?) ?? '';
            if (!_events.isClosed) _events.add(SignalingEvent(type, data));
          } catch (error) {
            debugPrint('Allo : evenement d’appel illisible ($error).');
          }
        },
        onDone: () {
          debugPrint(
            'Allo : file d’événements fermée (code ${socket.closeCode}, '
            'raison ${socket.closeReason})',
          );
          // 4401 : le service d'appel ne connaît plus cette session (redemarrage
          // du backend). Inutile de reessayer : on previent l'interface.
          if (socket.closeCode == 4401) {
            _session = null;
            _closing = true;
            if (!_events.isClosed) {
              _events.add(const SignalingEvent('session_lost', {}));
            }
            return;
          }
          _scheduleReconnect();
        },
        onError: (_) => _scheduleReconnect(),
        cancelOnError: true,
      );
    } catch (error) {
      debugPrint('Allo : file d’événements indisponible ($error).');
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _socket = null;
    _keepAlive?.cancel();
    _keepAlive = null;
    if (_closing) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), () => unawaited(_openSocket()));
  }

  Future<List<Peer>> peers() async {
    final donnees = await _get('/dev/peers');
    final liste = (donnees['pairs'] as List<dynamic>? ?? const []);
    return [
      for (final brut in liste)
        Peer(
          id: (brut as Map<String, dynamic>)['id'] as String,
          nom: brut['nom'] as String? ?? '?',
          enLigne: brut['en_ligne'] as bool? ?? false,
        ),
    ];
  }

  /// Lance un appel : le backend cree la salle, previent l'autre telephone et
  /// rend l'acces LiveKit de l'appelant.
  Future<({String callId, LiveKitAccess acces})> startCall(
    String destinataire, {
    Language source = Language.fr,
    Language cible = Language.en,
    bool traduction = true,
  }) async {
    final donnees = await _post('/dev/calls', {
      'destinataire': destinataire,
      'traduction': traduction,
      'langue_source': source.code,
      'langue_cible': cible.code,
    });
    final appel = donnees['appel'] as Map<String, dynamic>;
    return (
      callId: appel['id'] as String,
      acces: _acces(donnees['livekit'] as Map<String, dynamic>),
    );
  }

  /// Accepte un appel entrant : rend l'acces LiveKit du destinataire.
  Future<LiveKitAccess> acceptCall(String callId) async {
    final donnees = await _post('/dev/calls/$callId/accept', const {});
    return _acces(donnees['livekit'] as Map<String, dynamic>);
  }

  Future<void> declineCall(String callId) async {
    await _post('/dev/calls/$callId/decline', const {});
  }

  Future<void> endCall(String callId) async {
    await _post('/dev/calls/$callId/end', const {});
  }

  LiveKitAccess _acces(Map<String, dynamic> brut) => LiveKitAccess(
        url: brut['url'] as String,
        jeton: brut['jeton'] as String,
        salle: brut['salle'] as String,
      );

  /// Oublie la session courante (backend redemarre, utilisateur deconnecte).
  void reset() {
    _closing = true;
    _retry?.cancel();
    _retry = null;
    _session = null;
    unawaited(_socket?.close() ?? Future<void>.value());
    _socket = null;
  }

  void dispose() {
    _closing = true;
    _keepAlive?.cancel();
    _retry?.cancel();
    _retry = null;
    unawaited(_socket?.close() ?? Future<void>.value());
    _socket = null;
    if (!_events.isClosed) _events.close();
  }
}
