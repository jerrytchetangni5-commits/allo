import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/settings/models/profile_dto.dart';

/// Session d'écoute des appels entrants, vivante pour toute l'application.
///
/// Elle s'appuie sur Supabase Realtime : la table `calls` est publiée et la
/// RLS ne livre que les appels où l'utilisateur est participant. Un INSERT
/// `en_attente` dont je suis le destinataire fait sonner l'application ; un
/// UPDATE vers un statut terminal (refusé, terminé, manqué) raccroche.
///
/// La présence en ligne est gérée par `PresenceNotifier` (canal
/// `allo-presence`) : cette session ne la démarre pas pour éviter un double
/// abonnement.
class NetworkCallsSession extends ChangeNotifier {
  NetworkCallsSession(this._ref);

  final Ref _ref;
  sb.SupabaseClient? _client;
  sb.RealtimeChannel? _channel;
  String? _userId;
  String? _listeningUserId;
  bool _disposed = false;
  bool _listening = false;

  bool get isListening => _listening;

  /// Commence à écouter les appels de [userId] (idempotent).
  Future<void> start(String userId) async {
    if (_disposed || _listeningUserId == userId) return;
    await stop();
    if (_disposed) return;
    final service = _ref.read(supabaseServiceProvider);
    final client = service?.client;
    if (client == null) return;
    _client = client;
    _userId = userId;
    final channel = client.channel('allo-calls-$userId').onPostgresChanges(
          event: sb.PostgresChangeEvent.all,
          schema: 'public',
          table: SupabaseSchema.callsTable,
          callback: _onCallsChange,
        );
    _channel = channel;
    channel.subscribe((status, error) {
      if (_disposed || _channel != channel) return;
      if (status == sb.RealtimeSubscribeStatus.subscribed) {
        _listeningUserId = userId;
        _setListening(true);
      } else if (status == sb.RealtimeSubscribeStatus.channelError ||
          status == sb.RealtimeSubscribeStatus.timedOut ||
          status == sb.RealtimeSubscribeStatus.closed) {
        debugPrint('Allo : appels temps réel indisponibles ($error).');
        _setListening(false);
      }
    });
  }

  /// Arrête l'écoute et retire le canal Realtime.
  Future<void> stop() async {
    final channel = _channel;
    final client = _client;
    _channel = null;
    _client = null;
    _userId = null;
    _listeningUserId = null;
    _setListening(false);
    if (client != null && channel != null) {
      try {
        await client.removeChannel(channel);
      } catch (_) {
        // Canal déjà fermé : rien à faire.
      }
    }
  }

  void _setListening(bool value) {
    if (_disposed || _listening == value) return;
    _listening = value;
    notifyListeners();
  }

  void _onCallsChange(sb.PostgresChangePayload payload) {
    if (_disposed || _userId == null) return;
    final row = payload.newRecord;
    switch (payload.eventType) {
      case sb.PostgresChangeEvent.insert:
        if (row[SupabaseSchema.callReceiverId]?.toString() != _userId) return;
        if (row[SupabaseSchema.callStatut]?.toString() !=
            SupabaseSchema.callStatusPending) {
          return;
        }
        unawaited(_onIncomingCall(row));
      case sb.PostgresChangeEvent.update:
        final statut = row[SupabaseSchema.callStatut]?.toString();
        if (statut != SupabaseSchema.callStatusDeclined &&
            statut != SupabaseSchema.callStatusEnded &&
            statut != SupabaseSchema.callStatusMissed) {
          return;
        }
        final callId = row[SupabaseSchema.callId]?.toString();
        if (callId == null || callId.isEmpty) return;
        final service = _ref.read(callServiceProvider);
        final active = service.current.call?.id;
        final phase = service.current.phase;
        if (active == callId &&
            phase != CallPhase.idle &&
            phase != CallPhase.ended) {
          unawaited(service.hangUp());
        }
      case sb.PostgresChangeEvent.delete:
      case sb.PostgresChangeEvent.all:
        break;
    }
  }

  Future<void> _onIncomingCall(Map<String, dynamic> row) async {
    final callId = row[SupabaseSchema.callId]?.toString();
    final callerId = row[SupabaseSchema.callCallerId]?.toString();
    if (callId == null ||
        callId.isEmpty ||
        callerId == null ||
        callerId.isEmpty) {
      return;
    }
    final service = _ref.read(callServiceProvider);
    final currentPhase = service.current.phase;
    if (currentPhase != CallPhase.idle && currentPhase != CallPhase.ended) {
      return;
    }

    var callerName = 'Inconnu';
    var callerLanguage = Language.fromCode(
      row[SupabaseSchema.callCallerLanguage]?.toString(),
    );
    final client = _client;
    if (client != null) {
      try {
        final rows = await client
            .from(SupabaseSchema.profilesTable)
            .select()
            .eq(SupabaseSchema.profileId, callerId)
            .limit(1);
        if (rows.isNotEmpty) {
          final profile = Map<String, dynamic>.from(rows.first as Map);
          callerName = ProfileDto.displayNameFromRow(profile);
          callerLanguage ??= Language.fromCode(
            profile[SupabaseSchema.profileLanguage]?.toString(),
          );
        }
      } catch (error) {
        debugPrint('Allo : profil de l’appelant indisponible ($error).');
      }
    }
    if (_disposed) return;

    final targetLanguage = Language.fromCode(
          row[SupabaseSchema.callCalleeLanguage]?.toString(),
        ) ??
        Language.fr;
    unawaited(
      service.handleIncomingEvent(
        IncomingCall(
          id: callId,
          caller: CallParty(
            id: callerId,
            name: callerName,
            subtitle: 'Appel entrant',
            language: callerLanguage ?? Language.fr,
          ),
          targetLanguage: targetLanguage,
          translationReady:
              row[SupabaseSchema.callTranslationRequested] == true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    final channel = _channel;
    final client = _client;
    _channel = null;
    _client = null;
    _userId = null;
    _listeningUserId = null;
    _listening = false;
    if (client != null && channel != null) {
      unawaited(
        client.removeChannel(channel).then<void>((_) {}, onError: (_) {}),
      );
    }
    super.dispose();
  }
}

/// Session unique de l'application (créée au premier accès, détruite à la fin).
final networkCallsSessionProvider = Provider<NetworkCallsSession>((ref) {
  final session = NetworkCallsSession(ref);
  final auth = ref.watch(authSessionProvider);
  if (AlloConfig.networkCalls && auth is AuthSignedIn) {
    final userId = auth.session.userId;
    debugPrint('Allo : écoute des appels — api=${AlloConfig.apiBaseUrl}');
    unawaited(session.start(userId));
  }
  ref.onDispose(session.dispose);
  return session;
});
