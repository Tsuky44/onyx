import 'storage_filters.dart';

/// Les tris tout faits : les questions qu'on se pose pour faire de la place, à
/// un appui. Chacun n'est qu'un réglage des filtres ([StorageFilters]), qui
/// laisse « Ajouté », « Taille » et la recherche tels qu'ils sont.
enum StoragePreset {
  all,

  /// Jamais lancés par personne.
  never,

  /// Regardés un jour, mais pas depuis [kStorageDefaultMonths] mois.
  forgotten,

  /// Finis par tous ceux qui les ont demandés.
  seen;

  StorageFilters applyTo(StorageFilters filters) => filters.copyWith(
        watched: switch (this) {
          StoragePreset.never =>
            const StorageDateFilter(mode: StorageDateMode.never),
          StoragePreset.forgotten =>
            const StorageDateFilter(mode: StorageDateMode.olderThan),
          StoragePreset.all || StoragePreset.seen => const StorageDateFilter(),
        },
        requested: const StorageDateFilter(),
        seenByRequesters: this == StoragePreset.seen,
      );

  /// Le tri tout fait que disent ces filtres ; nul quand « Regardé » ou
  /// « Demandé » ont été réglés à la main, dans la liste en une colonne.
  static StoragePreset? of(StorageFilters filters) {
    if (filters.requested.isActive) return null;
    final watched = filters.watched;
    if (filters.seenByRequesters) {
      return watched.isActive ? null : StoragePreset.seen;
    }
    return switch (watched.mode) {
      StorageDateMode.any => StoragePreset.all,
      StorageDateMode.never => StoragePreset.never,
      StorageDateMode.olderThan when watched.months == kStorageDefaultMonths =>
        StoragePreset.forgotten,
      _ => null,
    };
  }
}
