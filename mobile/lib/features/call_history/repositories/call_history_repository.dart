import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/calls_api.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/shared/models/call_log_entry.dart';
import 'package:allo/shared/models/contact.dart';

/// Journal des appels.
abstract class CallHistoryRepository {
  bool get isSimulated;

  Stream<void> get changes;

  Future<List<CallLogEntry>> fetch();
}

class DemoCallHistoryRepository implements CallHistoryRepository {
  DemoCallHistoryRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  Stream<void> get changes => _backend.callLogChanged;

  @override
  Future<List<CallLogEntry>> fetch() => _backend.fetchCallLog();
}

/// Historique réel : `GET /calls` du backend FastAPI, enrichi avec les
/// contacts connus et les colonnes de traduction figées sur l'appel.
class RemoteCallHistoryRepository implements CallHistoryRepository {
  RemoteCallHistoryRepository({
    required CallsApi callsApi,
    required String userId,
    required Future<List<Contact>> Function() loadContacts,
  })  : _callsApi = callsApi,
        _userId = userId,
        _loadContacts = loadContacts;

  final CallsApi _callsApi;
  final String _userId;
  final Future<List<Contact>> Function() _loadContacts;

  @override
  bool get isSimulated => false;

  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  Future<List<CallLogEntry>> fetch() async {
    final rows = await _callsApi.listCalls();
    final contacts = await _loadContacts();
    final byId = <String, Contact>{
      for (final contact in contacts) contact.id: contact,
    };
    final entries = <CallLogEntry>[];
    for (final row in rows) {
      final entry = _mapRow(row, byId);
      if (entry != null) entries.add(entry);
    }
    entries.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return entries;
  }

  CallLogEntry? _mapRow(Map<String, dynamic> row, Map<String, Contact> byId) {
    final id = row[SupabaseSchema.callId]?.toString();
    final callerId = row[SupabaseSchema.callCallerId]?.toString();
    final receiverId = row[SupabaseSchema.callReceiverId]?.toString();
    if (id == null || id.isEmpty || callerId == null || receiverId == null) {
      return null;
    }

    final bool mine;
    final String otherId;
    if (callerId == _userId) {
      mine = true;
      otherId = receiverId;
    } else if (receiverId == _userId) {
      mine = false;
      otherId = callerId;
    } else {
      return null;
    }

    final statut = row[SupabaseSchema.callStatut]?.toString() ?? '';
    final CallDirection direction;
    if (mine) {
      direction = CallDirection.outgoing;
    } else if (statut == SupabaseSchema.callStatusMissed) {
      direction = CallDirection.missed;
    } else {
      direction = CallDirection.incoming;
    }

    final startedAt = _parseDate(
          row[SupabaseSchema.callDateDebut] ??
              row[SupabaseSchema.callCreatedAt],
        ) ??
        DateTime.fromMillisecondsSinceEpoch(0);

    Duration? duration;
    if (statut == SupabaseSchema.callStatusEnded) {
      final raw = row[SupabaseSchema.callDuree];
      if (raw is num) duration = Duration(seconds: raw.round());
      if (raw is String) {
        final parsed = num.tryParse(raw);
        if (parsed != null) duration = Duration(seconds: parsed.round());
      }
    }

    final translated =
        row[SupabaseSchema.callTranslationEnabled] == true;

    final otherLanguage = Language.fromCode(
          (mine
                  ? row[SupabaseSchema.callCalleeLanguage]
                  : row[SupabaseSchema.callCallerLanguage])
              ?.toString(),
        ) ??
        Language.fr;

    final contact = byId[otherId] ??
        Contact(
          id: otherId,
          displayName: 'Contact inconnu',
          language: otherLanguage,
        );

    return CallLogEntry(
      id: id,
      contact: contact,
      direction: direction,
      startedAt: startedAt,
      duration: duration,
      translated: translated,
    );
  }

  static DateTime? _parseDate(Object? raw) {
    final text = raw?.toString().trim();
    if (text == null || text.isEmpty) return null;
    return DateTime.tryParse(text)?.toLocal();
  }
}

/// MODE RÉEL sans backend configuré : l'écran affiche clairement que
/// l'historique n'est pas disponible plutôt qu'une liste vide trompeuse.
class UnconfiguredCallHistoryRepository implements CallHistoryRepository {
  @override
  bool get isSimulated => false;

  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  Future<List<CallLogEntry>> fetch() async {
    throw AppFailure.notConfigured("L'historique des appels");
  }
}
