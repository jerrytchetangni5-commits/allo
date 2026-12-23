import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/call_identity_store.dart';
import 'package:allo/core/services/network_calls_session.dart';
import 'package:allo/core/services/signaling_client.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/language_selector.dart';

/// Appels réels : nom, langue, présence et appel direct.
///
/// La connexion vit dans [networkCallsSessionProvider] : elle reste active
/// même quand cet écran n'est plus affiché, sinon un appel entrant ne
/// sonnerait qu'ici.
class NetworkCallsPanel extends ConsumerStatefulWidget {
  const NetworkCallsPanel({super.key});

  @override
  ConsumerState<NetworkCallsPanel> createState() => _NetworkCallsPanelState();
}

class _NetworkCallsPanelState extends ConsumerState<NetworkCallsPanel> {
  final TextEditingController _nom = TextEditingController(text: 'Moi');
  StreamSubscription<List<Peer>>? _abonnement;
  List<Peer> _pairs = const [];
  Language _langue = Language.fr;
  String _profilVocal = '';
  bool _enCours = false;
  String? _erreur;
  String? _statut;

  NetworkCallsSession get _session => ref.read(networkCallsSessionProvider);

  /// Seuls les appareils joignables sont proposés : une liste de comptes hors
  /// ligne n'aide personne et allonge l'écran pour rien.
  List<Peer> get _enLigne => _pairs.where((pair) => pair.enLigne).toList();

  @override
  void initState() {
    super.initState();
    _abonnement = _session.peersStream.listen((pairs) {
      if (mounted) setState(() => _pairs = pairs);
    });
    unawaited(_reprendreIdentite());
  }

  Future<void> _reprendreIdentite() async {
    final identite = await ref.read(callIdentityStoreProvider).read();
    if (!mounted) return;
    setState(() {
      if (identite.nom.isNotEmpty) _nom.text = identite.nom;
      _langue = Language.fromCode(identite.langue) ?? Language.fr;
      _profilVocal = identite.profil;
      _pairs = _session.peers;
    });
  }

  @override
  void dispose() {
    _abonnement?.cancel();
    _nom.dispose();
    super.dispose();
  }

  Future<void> _connecter() async {
    final nom = _nom.text.trim();
    if (nom.isEmpty) return;
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    try {
      await _session.connect(nom, langue: _langue, profil: _profilVocal);
      if (!mounted) return;
      setState(() => _statut = 'En ligne : $nom');
    } catch (error) {
      if (!mounted) return;
      setState(() => _erreur = 'Connexion impossible : $error');
    } finally {
      if (mounted) setState(() => _enCours = false);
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
              language: _langue,
            ),
            withTranslation: true,
            target: _langue == Language.fr ? Language.en : Language.fr,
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
    final connected = _session.isConnected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Appels réels', style: AlloText.heading)),
            if (connected)
              Pressable(
                onPressed: () => unawaited(_session.refresh()),
                semanticLabel: 'Actualiser la liste des correspondants',
                haptic: HapticKind.selection,
                minSize: 40,
                child: const AlloIcon(
                  AlloGlyph.restart,
                  size: 18,
                  color: AlloColors.stone,
                ),
              ),
          ],
        ),
        const SizedBox(height: AlloSpace.xs),
        if (connected)
          Row(
            children: [
              const AlloIcon(AlloGlyph.check, size: 16, color: AlloColors.verdigris),
              const SizedBox(width: AlloSpace.xs),
              Expanded(
                child: Text(
                  _statut ?? 'En ligne',
                  style: AlloText.caption.copyWith(color: AlloColors.verdigris),
                ),
              ),
            ],
          )
        else ...[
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
              LanguageSelector(
                selected: _langue,
                onChanged: (langue) => setState(() => _langue = langue),
                semanticLabel: 'Ma langue',
              ),
            ],
          ),
          const SizedBox(height: AlloSpace.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  _profilVocal.isEmpty
                      ? 'Sans voix clonée, vos traductions seront lues par un '
                          'timbre du catalogue.'
                      : 'Votre voix clonée est prête.',
                  style: AlloText.caption.copyWith(
                    color: _profilVocal.isEmpty
                        ? AlloColors.mist
                        : AlloColors.verdigris,
                  ),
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
        ],
        if (connected) ...[
          const SizedBox(height: AlloSpace.xs),
          if (_enLigne.isEmpty)
            Text(
              'Aucun autre appareil en ligne pour le moment.',
              style: AlloText.caption.copyWith(color: AlloColors.mist),
            )
          else
            for (final pair in _enLigne.take(4))
              _PeerRow(pair: pair, onPressed: () => _appeler(pair)),
        ],
        if (_erreur != null) ...[
          const SizedBox(height: AlloSpace.xs),
          Text(
            _erreur!,
            style: AlloText.caption.copyWith(color: AlloColors.madderSoft),
          ),
        ],
        const SizedBox(height: AlloSpace.md),
        const Divider(),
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
    return Pressable(
      onPressed: onPressed,
      semanticLabel: 'Appeler ${pair.nom}',
      haptic: HapticKind.selection,
      minSize: 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AlloSpace.sm),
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
              'Appeler',
              style: AlloText.label.copyWith(color: AlloColors.amber),
            ),
          ],
        ),
      ),
    );
  }
}
