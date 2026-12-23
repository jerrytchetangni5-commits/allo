import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/call_identity_store.dart';
import 'package:allo/core/services/signaling_client.dart';

/// Session d'appel de l'appareil, vivante pour toute l'application.
///
/// Sans elle, la présence et la sonnerie ne fonctionnaient que sur l'onglet
/// Contacts : un appel entrant ailleurs ne sonnait pas. Elle se connecte une
/// fois, écoute la file d'événements et transmet les appels au service d'appel.
class NetworkCallsSession {
  NetworkCallsSession(this._ref);

  final Ref _ref;
  StreamSubscription<SignalingEvent>? _abonnement;
  Timer? _relance;
  Timer? _garde;
  bool _closing = false;

  CallSession? get session => _ref.read(signalingProvider)?.session;
  bool get isConnected => session != null;
  List<Peer> get peers => _peers;
  List<Peer> _peers = const [];

  final StreamController<List<Peer>> _peersController =
      StreamController<List<Peer>>.broadcast();
  Stream<List<Peer>> get peersStream => _peersController.stream;

  SignalingClient? get _signal => _ref.read(signalingProvider);

  /// Se connecte (ou retrouve la session) et reste à l'écoute.
  /// Surveillance : si le socket est tombé (mise en veille, changement de
  /// réseau), on se reconnecte sans attendre une action de l'utilisateur.
  void _surveiller() {
    _garde?.cancel();
    _garde = Timer.periodic(const Duration(seconds: 25), (_) {
      final signal = _signal;
      if (signal == null || _closing) return;
      final perdue = signal.session == null || !signal.isConnected;
      if (perdue) {
        debugPrint('Allo : session ou socket perdu, reconnexion');
        unawaited(ensureConnected());
      }
    });
  }

  Future<void> ensureConnected() async {
    debugPrint('Allo : session d’appel — connexion demandée');
    final signal = _signal;
    if (signal == null || _closing) return;
    if (signal.session != null && signal.isConnected) {
      await refresh();
      return;
    }
    final identite = await _ref.read(callIdentityStoreProvider).read();
    if (identite.nom.trim().isEmpty) return; // rien à faire sans nom
    try {
      await signal.connect(
        identite.nom,
        langue: identite.langue,
        profil: identite.profil,
      );
      await _abonnement?.cancel();
      _abonnement = signal.events.listen(_surEvenement);
      _surveiller();
      await refresh();
    } catch (error) {
      debugPrint('Allo : session d’appel indisponible ($error).');
      _relance?.cancel();
      _relance = Timer(const Duration(seconds: 8), () => unawaited(ensureConnected()));
    }
  }

  /// Connexion explicite depuis l'interface (bouton « Me connecter »).
  Future<void> connect(String nom, {required Language langue, String profil = ''}) async {
    final signal = _signal;
    if (signal == null) return;
    final session = await signal.connect(nom, langue: langue.code, profil: profil);
    await _ref
        .read(callIdentityStoreProvider)
        .merge(nom: session.nom, langue: langue.code);
    await _abonnement?.cancel();
    _abonnement = signal.events.listen(_surEvenement);
    _surveiller();
    await refresh();
  }

  Future<void> refresh() async {
    final signal = _signal;
    if (signal?.session == null) return;
    try {
      _publier(await signal!.peers());
    } catch (error) {
      debugPrint('Allo : liste des correspondants indisponible ($error).');
    }
  }

  void _publier(List<Peer> pairs) {
    _peers = pairs;
    if (!_peersController.isClosed) _peersController.add(pairs);
  }

  void _surEvenement(SignalingEvent evenement) {
    final service = _ref.read(callServiceProvider);
    switch (evenement.type) {
      case 'presence':
        unawaited(refresh());
      case 'incoming_call':
        final appel = evenement.appel;
        if (appel == null) return;
        final appelant = appel['appelant'] as Map<String, dynamic>?;
        unawaited(service.handleIncomingEvent(IncomingCall(
          id: appel['id'] as String,
          caller: CallParty(
            id: appelant?['id'] as String? ?? 'inconnu',
            name: appelant?['nom'] as String? ?? 'Inconnu',
            subtitle: 'Appel entrant',
            language: Language.fromCode(appel['langue_source'] as String?) ?? Language.fr,
          ),
          targetLanguage: Language.fromCode(appel['langue_cible'] as String?) ?? Language.fr,
          translationReady: appel['traduction'] as bool? ?? true,
        )));
      case 'call_declined':
      case 'call_ended':
        unawaited(service.hangUp());
      case 'session_lost':
        unawaited(_abonnement?.cancel() ?? Future<void>.value());
        _abonnement = null;
        _signal?.reset();
        _publier(const []);
        // Le service d'appel ne connait plus notre cle : on se reinscrit.
        _relance?.cancel();
        _relance = Timer(const Duration(seconds: 2), () => unawaited(ensureConnected()));
      default:
        break;
    }
  }

  void dispose() {
    _closing = true;
    _garde?.cancel();
    _relance?.cancel();
    _relance = null;
    unawaited(_abonnement?.cancel() ?? Future<void>.value());
    _abonnement = null;
    if (!_peersController.isClosed) _peersController.close();
  }
}

/// Session unique de l'application (créée au premier accès, détruite à la fin).
final networkCallsSessionProvider = Provider<NetworkCallsSession>((ref) {
  final session = NetworkCallsSession(ref);
  debugPrint('Allo : session d’appel — api=${AlloConfig.apiUrl}');
  if (AlloConfig.networkCalls) {
    unawaited(session.ensureConnected());
  }
  ref.onDispose(session.dispose);
  return session;
});
