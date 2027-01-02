import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import 'storage_poster.dart';
import 'storage_query.dart';
import 'storage_target.dart';
import 'storage_texts.dart';

/// Les colonnes du tableau d'un écran d'ordinateur, dans la largeur qu'il a.
/// Elles suivent la taille du texte. « Ajouté » part la première, puis
/// « Demandé » : le titre garde de quoi se lire, et la fiche les dit toutes.
@immutable
class StorageDeskColumns {
  const StorageDeskColumns._(this.keys, this._scale);

  factory StorageDeskColumns.of(BuildContext context, double width) {
    final scale = MediaQuery.textScalerOf(context).scale(AppType.subhead) /
        AppType.subhead;
    return StorageDeskColumns._(
      [
        StorageSortKey.size,
        StorageSortKey.lastPlayed,
        if (width >= _requestedFrom * scale) StorageSortKey.requested,
        if (width >= _addedFrom * scale) StorageSortKey.added,
      ],
      scale,
    );
  }

  static const double _requestedFrom = 760;
  static const double _addedFrom = 900;

  final List<StorageSortKey> keys;
  final double _scale;

  double widthOf(StorageSortKey key) =>
      _scale *
      switch (key) {
        // Une petite fenêtre : la barre se raccourcit, le titre y gagne.
        StorageSortKey.size => keys.length > 2 ? 130 : 104,
        StorageSortKey.lastPlayed => 124,
        StorageSortKey.requested => 134,
        StorageSortKey.added => 112,
      };

  static const double gap = 20;

  /// La marge de la liste, à gauche de la case et après la dernière colonne.
  static const double inset = 8;
  static const double posterWidth = 38;

  @override
  bool operator ==(Object other) =>
      other is StorageDeskColumns &&
      other.keys.length == keys.length &&
      other._scale == _scale;

  @override
  int get hashCode => Object.hash(keys.length, _scale);
}

/// Une ligne du tableau : sa case, et le reste, qui ouvre la fiche à côté. Pas
/// de corbeille : la fiche ouverte porte la suppression, et la sélection la
/// sienne.
class StorageDeskRow extends StatefulWidget {
  const StorageDeskRow({
    super.key,
    required this.item,
    required this.columns,
    required this.most,
    required this.open,
    required this.checked,
    required this.requestsAvailable,
    required this.onOpen,
    required this.onToggle,
  });

  final StorageItem item;
  final StorageDeskColumns columns;

  /// Le poids de la plus lourde des séries, auquel les barres se mesurent.
  final int most;

  /// Sa fiche est à l'écran.
  final bool open;
  final bool checked;
  final bool requestsAvailable;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  /// Une ligne dont chaque texte est rempli : la liste y mesure la hauteur des
  /// autres, à la taille de texte du moment.
  static Widget prototype(StorageDeskColumns columns) => ExcludeFocus(
        child: ExcludeSemantics(
          child: StorageDeskRow(
            item: _sample,
            columns: columns,
            most: 1,
            open: false,
            checked: false,
            requestsAvailable: true,
            onOpen: _nothing,
            onToggle: _nothing,
          ),
        ),
      );

  static final StorageItem _sample = StorageItem(
    id: -1,
    isShow: true,
    title: 'M',
    size: 1,
    episodeCount: 1,
    requests: [
      StorageRequest(requester: 'm', status: '', requestedAt: DateTime(2000)),
    ],
  );

  static void _nothing() {}

  @override
  State<StorageDeskRow> createState() => _StorageDeskRowState();
}

class _StorageDeskRowState extends State<StorageDeskRow> {
  bool _hovered = false;

  Color get _color {
    if (widget.open) return AppColors.surfaceHover;
    if (widget.checked) return AppColors.textPrimary.withValues(alpha: 0.06);
    return AppColors.textPrimary.withValues(alpha: _hovered ? 0.035 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: AppMotion.fade(context, AppMotion.micro),
        curve: AppMotion.curve,
        color: _color,
        foregroundDecoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: widget.open ? AppColors.textPrimary : Colors.transparent,
              width: 3,
            ),
            bottom: BorderSide(color: AppColors.glassBorder),
          ),
        ),
        child: Row(
          children: [
            const SizedBox(width: StorageDeskColumns.inset),
            StorageCheckbox(
              value: widget.checked,
              label: tr('Sélectionner {0}', [item.title]),
              onChanged: widget.onToggle,
              plain: true,
            ),
            Expanded(
              child: StorageTarget(
                label: item.title,
                value: storageSpokenRow(item,
                    requests: widget.requestsAvailable),
                selected: widget.open,
                onTap: widget.onOpen,
                onLongPress: widget.onToggle,
                builder: (context, _) => Padding(
                  padding: const EdgeInsets.fromLTRB(
                      10, 7, StorageDeskColumns.inset, 7),
                  child: _cells(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cells() {
    final item = widget.item;
    return Row(
      children: [
        StoragePoster(
          url: item.posterUrl,
          isShow: item.isShow,
          width: StorageDeskColumns.posterWidth,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 2),
              if (item.isPlaying)
                _line(storagePlayingText(item), color: AppColors.success)
              else
                _line(storageSubtitle(item)),
            ],
          ),
        ),
        for (final key in widget.columns.keys) ...[
          const SizedBox(width: StorageDeskColumns.gap),
          SizedBox(width: widget.columns.widthOf(key), child: _cell(key)),
        ],
      ],
    );
  }

  Widget _cell(StorageSortKey key) {
    final item = widget.item;
    return switch (key) {
      StorageSortKey.size => _size(),
      StorageSortKey.lastPlayed => StorageWatchedMark(
          item: item,
          text: storageWatchedText(item),
        ),
      StorageSortKey.requested => _requested(),
      StorageSortKey.added => _dated(
          _line(item.addedAt == null ? '—' : storageAgo(item.addedAt!)),
          item.addedAt,
        ),
    };
  }

  Widget _size() {
    final item = widget.item;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          formatBytes(item.size),
          maxLines: 1,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: AppType.body,
            fontWeight: FontWeight.w600,
            height: 1.35,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        // Les films pèsent presque tous pareil : leurs barres seraient pleines
        // du haut en bas et ne diraient rien.
        if (item.isShow) ...[
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: widget.most <= 0
                  ? 0
                  : (item.size / widget.most).clamp(0.0, 1.0),
              minHeight: 4,
              color: AppColors.textPrimary,
              backgroundColor: AppColors.textPrimary.withValues(alpha: 0.14),
            ),
          ),
        ],
      ],
    );
  }

  Widget _requested() {
    final item = widget.item;
    if (!widget.requestsAvailable) return _line('—');
    final who = item.requesters.join(', ');
    final date = item.requestedAt;
    if (date == null && who.isEmpty) {
      return _line(tr('Jamais demandé'), color: AppColors.textMuted);
    }
    return _dated(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (date != null)
            Text(
              storageAgo(date),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          if (who.isNotEmpty) _line(tr('par {0}', [who])),
        ],
      ),
      date,
    );
  }

  static Widget _dated(Widget child, DateTime? date) => date == null
      ? child
      : Tooltip(
          message: storageExactDate(date),
          triggerMode: TooltipTriggerMode.manual,
          child: child,
        );

  static Widget _line(String text, {Color color = AppColors.textSecondary}) =>
      Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: AppType.subhead,
          height: 1.35,
        ),
      );
}

/// Une pastille et la dernière lecture : verte, on s'en sert ; grise, oublié ;
/// orange, jamais lancé. Le texte le dit aussi.
class StorageWatchedMark extends StatelessWidget {
  const StorageWatchedMark({super.key, required this.item, required this.text});

  final StorageItem item;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tone = storageWatchedTone(item);
    final date = item.lastPlayedAt;
    final row = Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: item.isPlaying || date == null
                  ? tone
                  : AppColors.textSecondary,
              fontSize: AppType.subhead,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
    if (date == null) return row;
    return Tooltip(
      message: storageExactDate(date),
      triggerMode: TooltipTriggerMode.manual,
      child: row,
    );
  }
}
