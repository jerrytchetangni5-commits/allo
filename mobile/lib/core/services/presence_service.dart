import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/shared/models/presence.dart';

/// Présence en ligne des utilisateurs.
abstract class PresenceService {
  /// Vrai pour la démonstration : les statuts sont fictifs.
  bool get isSimulated;

  Map<String, PresenceInfo> get current;
  Stream<Map<String, PresenceInfo>> get changes;

  Future<void> start(String myUserId);
  Future<void> stop();
  void dispose();
}

/// Changement de statut programmé (démonstration).
class PresenceFlip {
  const PresenceFlip(this.after, this.userId, this.info);

  final Duration after;
  final String userId;
  final PresenceInfo info;
}

/// SERVICE SIMULÉ : statuts fictifs, signalés comme tels.
class DemoPresenceService implements PresenceService {
  DemoPresenceService({
    required Map<String, PresenceInfo> initial,
    this.flips = const [],
  }) : _current = Map<String, PresenceInfo>.of(initial);

  final List<PresenceFlip> flips;
  final StreamController<Map<String, PresenceInfo>> _controller =
      StreamController<Map<String, PresenceInfo>>.broadcast();
  final List<Timer> _timers = [];
  Map<String, PresenceInfo> _current;

  @override
  bool get isSimulated => true;

  @override
  Map<String, PresenceInfo> get current => Map.unmodifiable(_current);

  @override
  Stream<Map<String, PresenceInfo>> get changes => _controller.stream;

  @override
  Future<void> start(String myUserId) async {
    await stop();
    for (final flip in flips) {
      _timers.add(Timer(flip.after, () {
        _current = {..._current, flip.userId: flip.info};
        if (!_controller.isClosed) _controller.add(current);
      }));
    }
  }

  @override
  Future<void> stop() async {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  @override
  void dispose() {
    stop();
    _controller.close();
  }
}

/// Présence réelle avec Supabase Realtime Presence. Tant que le canal n'est
/// pas synchronisé, tout le monde reste « inconnu » : on n'affiche jamais
/// « en ligne » sans signal du serveur. Non vérifié contre un vrai projet.
class SupabasePresenceService implements PresenceService {
  SupabasePresenceService(this._client);

  final sb.SupabaseClient _client;
  final StreamController<Map<String, PresenceInfo>> _controller =
      StreamController<Map<String, PresenceInfo>>.broadcast();
  sb.RealtimeChannel? _channel;
  Map<String, PresenceInfo> _current = const {};
  bool _synced = false;

  @override
  bool get isSimulated => false;

  @override
  Map<String, PresenceInfo> get current => Map.unmodifiable(_current);

  @override
  Stream<Map<String, PresenceInfo>> get changes => _controller.stream;

  @override
  Future<void> start(String myUserId) async {
    await stop();
    final channel = _client.channel(SupabaseSchema.presenceChannel);
    channel
        .onPresenceSync((_) => _onSync(channel))
        .subscribe((status, error) async {
      if (status == sb.RealtimeSubscribeStatus.subscribed) {
        await channel.track({
          SupabaseSchema.presenceUserKey: myUserId,
          'online_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    });
    _channel = channel;
  }

  void _onSync(sb.RealtimeChannel channel) {
    final online = <String>{};
    for (final state in channel.presenceState()) {
      for (final presence in state.presences) {
        final id = presence.payload[SupabaseSchema.presenceUserKey];
        if (id != null) online.add(id.toString());
      }
    }
    _synced = true;
    final next = <String, PresenceInfo>{};
    for (final id in online) {
      next[id] = const PresenceInfo(PresenceState.online);
    }
    // Les absents du canal, une fois synchronisé, sont hors ligne :
    // on les marque lors de la lecture (voir PresenceNotifier).
    _current = next;
    if (!_controller.isClosed) _controller.add(current);
  }

  /// Vrai quand le canal a été synchronisé au moins une fois.
  bool get isSynced => _synced;

  @override
  Future<void> stop() async {
    final channel = _channel;
    _channel = null;
    _synced = false;
    _current = const {};
    if (channel != null) await _client.removeChannel(channel);
  }

  @override
  void dispose() {
    stop();
    _controller.close();
  }
}
