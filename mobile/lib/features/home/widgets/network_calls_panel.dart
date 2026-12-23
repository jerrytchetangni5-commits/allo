import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/call_identity_store.dart';
import 'package:allo/core/services/signaling_client.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/language_selector.dart';

/// Appels réels : on se connecte sous un nom, on voit qui est en ligne, on
/// appelle. La sonnerie, la réponse et le refus passent par la signalisation ;
/// la voix passe ensuite par LiveKit, entre les deux appareils.
class NetworkCallsPanel extends ConsumerStatefulWidget {
  const NetworkCallsPanel({super.key});

  @override
  ConsumerState<NetworkCallsPanel> createState() => _NetworkCallsPanelState();
}

class _NetworkCallsPanelState extends ConsumerState<NetworkCallsPanel> {
  final TextEditingController _nom = TextEditingController(text: 'Moi');
  Language _langue = Language.fr;
  String _profilVocal = '';
  StreamSubscription<SignalingEvent>? _abonnement;
  List<Peer> _pairs = const [];
  bool _enCours = false;
  String? _erreur;
  String? _statut;

  SignalingClient? get _signal => ref.read(signalingProvider);

  @override
  void initState() {
    super.initState();
    // L'app se souvient du nom saisi : après un redémarrage, on se reconnecte
    // tout seul au lieu de redemander le nom à chaque fois.
    unawaited(_reprendreSession());
  }

  CallIdentityStore get _magasin => ref.read(callIdentityStoreProvider);

  Future<void> _reprendreSession() async {
    final identite = await _magasin.read();
    if (!mounted) return;
    setState(() {
      _nom.text = identite.nom.isEmpty ? _nom.text : identite.nom;
      _langue = Language.fromCode(identite.langue) ?? Language.fr;
      _profilVocal = identite.profil;
    });
    // Nom déjà connu : on se reconnecte sans rien demander.
    if (identite.nom.isNotEmpty) await _connecter();
  }

  @override
  void dispose() {
    _abonnement?.cancel();
    _nom.dispose();
    super.dispose();
  }

  Future<void> _connecter() async {
    final signal = _signal;
    if (signal == null) return;
    setState(() {
      _enCours = true;
      _erreur = null;
      _statut = null;
    });
    try {
      final session = await signal.connect(
        _nom.text.trim(),
        langue: _langue.code,
        profil: _profilVocal,
      );
      await _magasin.merge(nom: session.nom, langue: _langue.code);
      await _abonnement?.cancel();
      _abonnement = signal.events.listen(_surEvenement);
      await _rafraichir();
      if (!mounted) return;
      setState(() => _statut = 'En ligne : ${session.nom}');
    } catch (error) {
      if (!mounted) return;
      setState(() => _erreur = 'Connexion impossible : $error');
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  Future<void> _rafraichir() async {
    final signal = _signal;
    if (signal?.session == null) return;
    try {
      final pairs = await signal!.peers();
      if (!mounted) return;
      setState(() => _pairs = pairs);
    } catch (error) {
      if (!mounted) return;
      setState(() => _erreur = 'Liste indisponible : $error');
    }
  }

  void _surEvenement(SignalingEvent evenement) {
    switch (evenement.type) {
      case 'presence':
        unawaited(_rafraichir());
      case 'incoming_call':
        final appel = evenement.appel;
        if (appel == null) return;
        final appelant = appel['appelant'] as Map<String, dynamic>?;
        final source = Language.fromCode(appel['langue_source'] as String?);
        final cible = Language.fromCode(appel['langue_cible'] as String?);
        final entrant = IncomingCall(
          id: appel['id'] as String,
          caller: CallParty(
            id: appelant?['id'] as String? ?? 'inconnu',
            name: appelant?['nom'] as String? ?? 'Inconnu',
            subtitle: 'Appel entrant',
            language: source ?? Language.fr,
          ),
          targetLanguage: cible ?? Language.fr,
          translationReady: appel['traduction'] as bool? ?? true,
        );
        unawaited(ref.read(callServiceProvider).handleIncomingEvent(entrant));
      case 'session_lost':
        unawaited(_abonnement?.cancel() ?? Future<void>.value());
        _abonnement = null;
        _signal?.reset();
        if (!mounted) return;
        setState(() {
          _pairs = const [];
          _statut = null;
          _erreur = 'Session expirée (le service d’appel a redémarré) : '
              'reconnectez-vous.';
        });
      case 'call_declined':
      case 'call_ended':
        // L'autre côté a raccroché ou refusé : on ferme la salle de notre côté.
        unawaited(ref.read(callServiceProvider).hangUp());
      default:
        break;
    }
  }

  Future<void> _appeler(Peer pair) async {
    setState(() {
      _erreur = null;
      _statut = 'Appel de ${pair.nom}…';
    });
    try {
      await ref.read(callServiceProvider).startCall(
            CallParty(
              id: pair.id,
              name: pair.nom,
              subtitle: 'En ligne',
              language: Language.fr,
            ),
            withTranslation: true,
            target: Language.en,
          );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statut = null;
        _erreur = 'Appel impossible : $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = _signal?.session != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Appels réels', style: AlloText.heading),
        const SizedBox(height: AlloSpace.xs),
        Text(
          connected
              ? 'Votre nom apparaît dans la liste des autres appareils.'
              : 'Entrez votre nom : les autres appareils vous verront en ligne.',
          style: AlloText.body.copyWith(color: AlloColors.stone),
        ),
        const SizedBox(height: AlloSpace.md),
        if (!connected) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  'Je parle',
                  style: AlloText.label.copyWith(color: AlloColors.stone),
                ),
              ),
              LanguageSelector(
                selected: _langue,
                onChanged: (langue) async {
                  setState(() => _langue = langue);
                  await _magasin.merge(langue: langue.code);
                },
                semanticLabel: 'Ma langue',
              ),
            ],
          ),
          const SizedBox(height: AlloSpace.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nom,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _connecter(),
                  decoration: const InputDecoration(labelText: 'Votre nom'),
                ),
              ),
              const SizedBox(width: AlloSpace.sm),
              AlloButton(
                label: 'Me connecter',
                expand: false,
                loading: _enCours,
                onPressed: _connecter,
              ),
            ],
          ),
          const SizedBox(height: AlloSpace.xs),
          Text(
            _profilVocal.isEmpty
                ? 'Aucune voix clonée : vos traductions seront lues par un timbre '
                    'du catalogue. Enregistrez votre voix dans l’inscription pour '
                    'entendre la vôtre.'
                : 'Votre voix clonée est prête : vos traductions seront dites '
                    'avec elle.',
            style: AlloText.caption.copyWith(
              color: _profilVocal.isEmpty ? AlloColors.mist : AlloColors.verdigris,
            ),
          ),
        ] else ...[
          Row(
            children: [
              const AlloIcon(AlloGlyph.check, size: 18, color: AlloColors.verdigris),
              const SizedBox(width: AlloSpace.sm),
              Expanded(
                child: Text(
                  _statut ?? 'En ligne',
                  style: AlloText.body.copyWith(color: AlloColors.verdigris),
                ),
              ),
              Pressable(
                onPressed: _rafraichir,
                semanticLabel: 'Actualiser la liste des correspondants',
                haptic: HapticKind.selection,
                minSize: 40,
                child: const AlloIcon(AlloGlyph.restart, size: 18, color: AlloColors.stone),
              ),
            ],
          ),
          const SizedBox(height: AlloSpace.sm),
          if (_pairs.isEmpty)
            Text(
              'Aucun autre appareil connecté pour le moment. Ouvrez l’app sur un '
              'second téléphone et connectez-vous avec un autre nom.',
              style: AlloText.caption.copyWith(color: AlloColors.mist),
            )
          else
            for (final pair in _pairs)
              _PeerRow(pair: pair, onPressed: () => _appeler(pair)),
        ],
        if (_erreur != null) ...[
          const SizedBox(height: AlloSpace.sm),
          Text(_erreur!, style: AlloText.caption.copyWith(color: AlloColors.madderSoft)),
        ],
      ],
    );
  }
}

class _PeerRow extends StatelessWidget {
  const _PeerRow({required this.pair, required this.onPressed});

  final Peer pair;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Pressable(
          onPressed: onPressed,
          semanticLabel: 'Appeler ${pair.nom}',
          haptic: HapticKind.selection,
          minSize: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AlloSpace.md),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: pair.enLigne ? AlloColors.verdigris : AlloColors.mist,
                  ),
                ),
                const SizedBox(width: AlloSpace.sm),
                Expanded(child: Text(pair.nom, style: AlloText.title)),
                Text(
                  pair.enLigne ? 'Appeler' : 'Hors ligne',
                  style: AlloText.label.copyWith(
                    color: pair.enLigne ? AlloColors.amber : AlloColors.mist,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(),
      ],
    );
  }
}
