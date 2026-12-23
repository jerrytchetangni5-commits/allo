import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/shared/models/call_log_entry.dart';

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

/// MODE RÉEL : le contrat de récupération de l'historique doit être validé avec
/// le Membre 2. Aucune route HTTP ni table n'est inventée : l'écran affiche
/// honnêtement que la fonction n'est pas encore disponible.
class UnconfiguredCallHistoryRepository implements CallHistoryRepository {
  @override
  bool get isSimulated => false;

  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  Future<List<CallLogEntry>> fetch() async {
    throw AppFailure.contractPending('L’historique des appels');
  }
}
