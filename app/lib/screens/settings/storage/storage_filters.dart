/// Les filtres du gestionnaire de stockage, à l'identique de ceux de MediaHub
/// (`_utils/storage-filters.ts`) : mêmes modes, mêmes bornes, même calendrier.
///
/// Rien ici ne dessine ni ne traduit : c'est le calcul, testé seul.
library;

/// Le nombre de mois proposé quand un filtre de date s'allume.
const int kStorageDefaultMonths = 6;

/// Les bornes du nombre de mois, comme dans MediaHub (vingt ans au plus).
const int kStorageMinMonths = 1;
const int kStorageMaxMonths = 240;

/// Les tailles minimales proposées, en Go. 0 : pas de minimum.
const List<int> kStorageMinSizes = [0, 1, 5, 10, 20, 50, 100];

/// Le Go du filtre de taille, en octets : celui de MediaHub (1024³), pour que
/// le même filtre rende les mêmes titres des deux côtés. `formatBytes` écrit
/// les tailles en base 1000 : un titre de 10,2 Go affichés (9,5 Gio) n'est pas
/// dans « 10 Go et plus ».
const int kStorageBytesPerGb = 1024 * 1024 * 1024;

/// Ce qu'un filtre demande à une date. [any] ne demande rien ; [never] veut
/// une date absente (jamais regardé, jamais demandé).
enum StorageDateMode { any, never, olderOrNever, olderThan, within }

/// Un filtre sur une date : un mode, et un nombre de mois que seuls les trois
/// derniers modes lisent. Le nombre reste mémorisé quand on change de mode.
class StorageDateFilter {
  const StorageDateFilter({
    this.mode = StorageDateMode.any,
    this.months = kStorageDefaultMonths,
  });

  final StorageDateMode mode;
  final int months;

  bool get isActive => mode != StorageDateMode.any;

  bool get needsMonths =>
      mode != StorageDateMode.any && mode != StorageDateMode.never;

  StorageDateFilter copyWith({StorageDateMode? mode, int? months}) =>
      StorageDateFilter(
        mode: mode ?? this.mode,
        months: months ?? this.months,
      );

  /// Le test à appliquer à chaque titre, sur l'instant de sa date en
  /// millisecondes (nul : pas de date). L'échéance se calcule une fois, pas
  /// une fois par titre.
  bool Function(int? dateMs) testAt(DateTime now) {
    if (mode == StorageDateMode.any) return _keepsAll;
    if (mode == StorageDateMode.never) return _isAbsent;
    final cutoff = storageMonthsAgo(months, now).millisecondsSinceEpoch;
    switch (mode) {
      case StorageDateMode.olderThan:
        return (ms) => ms != null && ms < cutoff;
      case StorageDateMode.olderOrNever:
        return (ms) => ms == null || ms < cutoff;
      case StorageDateMode.within:
        return (ms) => ms != null && ms >= cutoff;
      case StorageDateMode.any:
      case StorageDateMode.never:
        return _keepsAll;
    }
  }

  static bool _keepsAll(int? dateMs) => true;

  static bool _isAbsent(int? dateMs) => dateMs == null;

  @override
  bool operator ==(Object other) =>
      other is StorageDateFilter &&
      other.mode == mode &&
      other.months == months;

  @override
  int get hashCode => Object.hash(mode, months);
}

/// Tous les filtres, cumulables. Le type (films ou séries) et la recherche
/// n'en font pas partie : « Réinitialiser » ne les touche pas.
class StorageFilters {
  const StorageFilters({
    this.watched = const StorageDateFilter(),
    this.requested = const StorageDateFilter(),
    this.added = const StorageDateFilter(),
    this.minSizeGb = 0,
    this.seenByRequesters = false,
  });

  final StorageDateFilter watched;
  final StorageDateFilter requested;
  final StorageDateFilter added;
  final int minSizeGb;

  /// Seulement ce que tous ses demandeurs ont fini : plus personne ne
  /// l'attend. Onyx seul le sait, MediaHub n'a pas ce filtre.
  final bool seenByRequesters;

  int get activeCount =>
      (watched.isActive ? 1 : 0) +
      (requested.isActive ? 1 : 0) +
      (added.isActive ? 1 : 0) +
      (minSizeGb > 0 ? 1 : 0) +
      (seenByRequesters ? 1 : 0);

  int get minBytes => minSizeGb * kStorageBytesPerGb;

  StorageFilters copyWith({
    StorageDateFilter? watched,
    StorageDateFilter? requested,
    StorageDateFilter? added,
    int? minSizeGb,
    bool? seenByRequesters,
  }) =>
      StorageFilters(
        watched: watched ?? this.watched,
        requested: requested ?? this.requested,
        added: added ?? this.added,
        minSizeGb: minSizeGb ?? this.minSizeGb,
        seenByRequesters: seenByRequesters ?? this.seenByRequesters,
      );

  @override
  bool operator ==(Object other) =>
      other is StorageFilters &&
      other.watched == watched &&
      other.requested == requested &&
      other.added == added &&
      other.minSizeGb == minSizeGb &&
      other.seenByRequesters == seenByRequesters;

  @override
  int get hashCode =>
      Object.hash(watched, requested, added, minSizeGb, seenByRequesters);
}

/// L'instant situé [months] mois calendaires avant [now].
///
/// Le même résultat que le `setMonth` de JavaScript, débordement compris : le
/// 31 mars moins un mois est le « 31 février », donc le 3 mars (le 2 une année
/// bissextile). [DateTime] normalise un mois et un jour hors bornes de la même
/// façon, d'où le calcul sur les champs et non sur une durée.
DateTime storageMonthsAgo(int months, DateTime now) {
  final local = now.toLocal();
  return DateTime(
    local.year,
    local.month - months,
    local.day,
    local.hour,
    local.minute,
    local.second,
    local.millisecond,
  );
}

/// Le nombre de mois que donne une saisie, comme le champ de MediaHub : un
/// nombre plafonné à [kStorageMaxMonths], ou nul tant que la saisie n'en est
/// pas un (vide, zéro) et ne doit rien changer.
int? parseStorageMonths(String raw) {
  final value = int.tryParse(raw.trim());
  if (value == null || value < kStorageMinMonths) return null;
  return value > kStorageMaxMonths ? kStorageMaxMonths : value;
}
