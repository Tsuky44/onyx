import 'package:flutter/foundation.dart';

import '../../../models/storage_admin.dart';

/// Où en est un titre d'une suppression groupée.
enum StorageDeleteStatus { pending, deleting, done, failed, skipped }

/// Le serveur actif n'est plus celui dont la liste a été lue. Les numéros des
/// titres ne veulent plus rien dire chez lui : rien ne part, et une
/// suppression groupée s'arrête là.
class StorageServerChanged implements Exception {
  const StorageServerChanged();

  @override
  String toString() => 'StorageServerChanged';
}

/// Le déroulé d'une suppression groupée, sans écran (celui de MediaHub,
/// `useStorageItems.deleteMultiple`).
///
/// La liste des titres est figée à l'ouverture : elle ne bouge pas quand les
/// lignes supprimées quittent la page. Une suppression à la fois, parce que
/// Sorraa, Radarr et Sonarr ne se sollicitent pas en parallèle. Un échec
/// n'arrête pas la suite, et sa raison se lit : MediaHub ne la disait pas.
class StorageBulkDelete extends ChangeNotifier {
  StorageBulkDelete({
    required List<StorageItem> targets,
    required Future<StorageDeleteReport> Function(StorageItem item) delete,
    required String Function(Object error) describeError,
    required String Function(StorageItem item) describePlaying,
    bool Function(Object error)? stopsOn,
    void Function(StorageItem item)? onDeleted,
  })  : targets = List.unmodifiable(targets),
        _delete = delete,
        _describeError = describeError,
        _describePlaying = describePlaying,
        _stopsOn = stopsOn,
        _onDeleted = onDeleted {
    for (final item in this.targets) {
      _statuses[item.id] = StorageDeleteStatus.pending;
    }
  }

  /// Les titres visés, dans l'ordre où ils seront supprimés.
  final List<StorageItem> targets;

  final Future<StorageDeleteReport> Function(StorageItem item) _delete;
  final String Function(Object error) _describeError;
  final String Function(StorageItem item) _describePlaying;

  /// Les échecs après lesquels on ne continue pas : le serveur travaille
  /// peut-être encore, et le titre suivant partirait en même temps.
  final bool Function(Object error)? _stopsOn;
  final void Function(StorageItem item)? _onDeleted;

  final Map<int, StorageDeleteStatus> _statuses = {};
  final Map<int, String> _reasons = {};

  bool _started = false;
  bool _finished = false;
  bool _stopRequested = false;
  bool _abandoned = false;
  StorageItem? _current;
  int _succeeded = 0;
  int _failed = 0;
  int _freedBytes = 0;
  int _requestsRemoved = 0;

  bool get started => _started;
  bool get finished => _finished;
  bool get running => _started && !_finished;

  /// « Interrompre » a été demandé : le titre en cours se termine, les
  /// suivants ne partent pas.
  bool get stopRequested => _stopRequested;

  /// Le titre en train d'être supprimé.
  StorageItem? get current => _current;

  int get total => targets.length;
  int get succeeded => _succeeded;
  int get failed => _failed;
  int get processed => _succeeded + _failed;

  /// Ceux qu'une interruption a laissés de côté.
  int get skipped => _finished ? total - processed : 0;
  int get freedBytes => _freedBytes;

  /// Les demandes que MediaHub a oubliées en chemin.
  int get requestsRemoved => _requestsRemoved;

  /// Ce que pèsent tous les titres visés.
  int get totalBytes => targets.fold(0, (sum, item) => sum + item.size);

  /// Les titres que quelqu'un regarde : ils compteront en échec.
  int get playingCount => targets.where((item) => item.isPlaying).length;

  StorageDeleteStatus statusOf(StorageItem item) =>
      _statuses[item.id] ?? StorageDeleteStatus.pending;

  /// Pourquoi ce titre est en échec, prêt à afficher.
  String? reasonOf(StorageItem item) => _reasons[item.id];

  /// Les titres, dans l'ordre où le résultat les montre : les échecs d'abord,
  /// ce sont eux qui demandent une décision.
  List<StorageItem> get byOutcome => [
        for (final status in const [
          StorageDeleteStatus.failed,
          StorageDeleteStatus.skipped,
          StorageDeleteStatus.done,
        ])
          for (final item in targets)
            if (statusOf(item) == status) item,
      ];

  /// Lance la suppression, une seule fois. Rend la main quand tout est fait
  /// ou qu'une interruption a pris effet.
  Future<void> run() async {
    if (_started) return;
    _started = true;
    _notify();

    for (final item in targets) {
      if (_stopRequested) {
        _statuses[item.id] = StorageDeleteStatus.skipped;
        continue;
      }
      if (item.isPlaying) {
        _fail(item, _describePlaying(item));
        _notify();
        continue;
      }

      _statuses[item.id] = StorageDeleteStatus.deleting;
      _current = item;
      _notify();

      final StorageDeleteReport report;
      try {
        report = await _delete(item);
      } catch (error) {
        _fail(item, _describeError(error));
        if (error is StorageServerChanged || (_stopsOn?.call(error) ?? false)) {
          _stopRequested = true;
        }
        _current = null;
        _notify();
        continue;
      }
      // Hors du `try` : un titre supprimé ne peut plus compter en échec.
      _statuses[item.id] = StorageDeleteStatus.done;
      _succeeded++;
      // Le poids annoncé de la liste, comme MediaHub : le gestionnaire a pu
      // effacer les fichiers lui-même, et Onyx n'en compterait rien.
      _freedBytes += item.size;
      _requestsRemoved += report.mediaHub?.requestsRemoved ?? 0;
      _current = null;
      try {
        _onDeleted?.call(item);
      } catch (error) {
        // Le titre est supprimé : une ligne restée à l'écran n'arrête pas la
        // suite, la liste est relue à la fin.
        debugPrint('StorageBulkDelete: ligne ${item.id} non retirée ($error)');
      }
      _notify();
    }

    _finished = true;
    _notify();
  }

  /// « Interrompre » : termine le titre en cours, puis s'arrête.
  void stop() {
    if (_stopRequested || _finished) return;
    _stopRequested = true;
    _notify();
  }

  /// L'écran qui la montrait est parti (déconnexion, page refermée de force).
  /// La suppression s'interrompt comme par « Interrompre », et ne prévient
  /// plus personne : supprimer à l'insu de celui qui regarde ailleurs serait
  /// pire que de s'arrêter.
  void abandon() {
    _abandoned = true;
    _stopRequested = true;
  }

  void _fail(StorageItem item, String reason) {
    _statuses[item.id] = StorageDeleteStatus.failed;
    _reasons[item.id] = reason;
    _failed++;
  }

  void _notify() {
    if (!_abandoned) notifyListeners();
  }
}
