import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_focus_ring.dart';
import '../../../utils/format.dart';
import 'storage_poster.dart';
import 'storage_query.dart';
import 'storage_target.dart';
import 'storage_texts.dart';
import 'storage_toolbar.dart';

/// Une ligne de la liste : sa case, le titre et ses chiffres (qui ouvrent le
/// détail), et sa suppression. Trois cibles côte à côte et non emboîtées : la
/// télécommande passe de l'une à l'autre par gauche et droite, et d'une ligne
/// à l'autre dans la même colonne.
///
/// Un seul fond pour les trois ([StorageRowSurface]), arrondi : le survol se lit
/// sur la ligne entière, et non sur la cible du milieu par-dessus un second
/// fond. L'anneau de focus du milieu entoure ce même fond, pour la même raison ;
/// la case et la corbeille gardent le leur.
class StorageRow extends StatefulWidget {
  const StorageRow({
    super.key,
    required this.item,
    required this.columns,
    required this.selected,
    required this.open,
    required this.requestsAvailable,
    required this.onOpen,
    required this.onToggle,
    required this.onDelete,
    this.onLongPress,
    this.blocked,
  });

  final StorageItem item;
  final StorageColumns columns;
  final bool selected;

  /// Son détail est ouvert à côté.
  final bool open;
  final bool requestsAvailable;
  final VoidCallback onOpen;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback? onLongPress;

  /// Pourquoi le titre ne peut pas être supprimé ; nul, il le peut.
  final String? blocked;

  /// Une ligne dont chaque texte est rempli : la liste y mesure la hauteur de
  /// toutes les autres (`SliverPrototypeExtentList`), à la taille de texte du
  /// moment. Hors du focus et des lecteurs d'écran : elle n'est pas à l'écran.
  static Widget prototype(StorageColumns columns) => ExcludeFocus(
        child: ExcludeSemantics(
          child: StorageRow(
            item: _sample,
            columns: columns,
            selected: false,
            open: false,
            requestsAvailable: true,
            onOpen: _nothing,
            onToggle: _nothing,
            onDelete: _nothing,
          ),
        ),
      );

  static final StorageItem _sample = StorageItem(
    id: -1,
    isShow: true,
    title: 'M',
    size: 1,
    episodeCount: 1,
    lastPlayedAt: DateTime(2000),
    requests: [
      StorageRequest(
          requester: 'm', status: '', requestedAt: DateTime(2000)),
    ],
  );

  static void _nothing() {}

  @override
  State<StorageRow> createState() => _StorageRowState();
}

class _StorageRowState extends State<StorageRow> {
  bool _hovered = false;
  bool _focused = false;

  void _hover(bool hovered) {
    if (_hovered != hovered) setState(() => _hovered = hovered);
  }

  void _focus(bool focused) {
    if (mounted && _focused != focused) setState(() => _focused = focused);
  }

  /// Un appui hors des trois cibles : l'air autour d'elles. Il fait ce que
  /// ferait la plus proche, sauf du côté de la corbeille : on ne supprime pas
  /// d'un appui à côté.
  void _tapAir(TapUpDetails details) {
    final side = StorageCheckbox.extentOf(context);
    final x = details.localPosition.dx;
    if (x < side) {
      widget.onToggle();
    } else if (x < (context.size?.width ?? 0) - side) {
      widget.onOpen();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _hover(true),
      onExit: (_) => _hover(false),
      // L'air entre deux fonds n'est pas un trou où le clic se perd. Les trois
      // cibles, au-dessus, gardent leurs appuis.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapUp: _tapAir,
        child: DecoratedBox(
          // Le trait sous la ligne, à part du fond : un bord droit ne suit pas
          // un arrondi. Il ne change avec aucun état.
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.glassBorder)),
          ),
          child: Padding(
            // Le fond ne touche jamais les traits ; le dernier pixel du bas est
            // celui du trait.
            padding: const EdgeInsets.only(
              top: StorageRowSurface.gap,
              bottom: StorageRowSurface.gap + 1,
            ),
            child: Stack(
              // La ligne garde la hauteur que la liste lui donne.
              fit: StackFit.passthrough,
              children: [
                StorageRowSurface(
                  selected: widget.selected,
                  open: widget.open,
                  hovered: _hovered,
                  child: _targets(context),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: TvFocusRing(
                      visible: _focused,
                      borderRadius:
                          BorderRadius.circular(StorageRowSurface.radius),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _targets(BuildContext context) {
    final item = widget.item;
    final blocked = widget.blocked;
    return Row(
      children: [
        StorageCheckbox(
          value: widget.selected,
          label: tr('Sélectionner {0}', [item.title]),
          onChanged: widget.onToggle,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: StorageTarget(
            label: item.title,
            value: _spoken,
            selected: widget.open ? true : null,
            onTap: widget.onOpen,
            onLongPress: widget.onLongPress,
            showRing: false,
            onFocusChange: _focus,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.symmetric(
                  vertical: 8 - StorageRowSurface.gap),
              child: _StorageRowBody(
                item: item,
                columns: widget.columns,
                requestsAvailable: widget.requestsAvailable,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: StorageCheckbox.extentOf(context),
          child: IconButton(
            tooltip: storageDeleteLabel(item.title, blocked: blocked),
            onPressed: blocked == null ? widget.onDelete : null,
            icon: const Icon(AppIcons.delete, size: 20),
          ),
        ),
      ],
    );
  }

  /// Ce qu'un lecteur d'écran dit de la ligne, d'un trait.
  String get _spoken {
    final item = widget.item;
    return [
      formatBytes(item.size),
      if (item.isShow) storageEpisodes(item.episodeCount),
      if (item.isPlaying)
        storagePlayingText(item)
      else
        storageWatchedSentence(item),
      if (widget.requestsAvailable) storageRequestedSentence(item),
    ].join(', ');
  }
}

/// Le fond d'une ligne, le seul : arrondi, sur toute sa largeur, case et
/// corbeille comprises. Il dit un état à la fois, sans jamais en superposer
/// deux ni bouger d'un pixel : cochée l'emporte sur ouverte, qui l'emporte sur
/// survolée.
class StorageRowSurface extends StatelessWidget {
  const StorageRowSurface({
    super.key,
    required this.selected,
    required this.open,
    required this.hovered,
    required this.child,
  });

  final bool selected;

  /// Son détail est ouvert à côté.
  final bool open;
  final bool hovered;
  final Widget child;

  /// L'air au-dessus et en dessous du fond, pris sur la marge de la ligne.
  static const double gap = 2;
  static const double radius = 12;

  Color get color {
    if (selected) return AppColors.primary.withValues(alpha: open ? 0.22 : 0.14);
    if (open) return AppColors.surfaceHover;
    if (hovered) return AppColors.surface;
    // La même teinte, éteinte : un fondu depuis le noir transparent passerait
    // par un gris sale.
    return AppColors.surface.withValues(alpha: 0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.fade(context, AppMotion.micro),
      curve: AppMotion.curve,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}

/// Ce que la ligne dit de son titre, en colonnes ou en lignes.
class _StorageRowBody extends StatelessWidget {
  const _StorageRowBody({
    required this.item,
    required this.columns,
    required this.requestsAvailable,
  });

  final StorageItem item;
  final StorageColumns columns;
  final bool requestsAvailable;

  @override
  Widget build(BuildContext context) =>
      columns.isTable ? _table() : _compact();

  static const _meta = TextStyle(
    color: AppColors.textSecondary,
    fontSize: AppType.footnote,
    height: 1.35,
  );

  Widget _poster() => StoragePoster(url: item.posterUrl, isShow: item.isShow);

  Widget _title() => Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: AppType.body,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
      );

  Widget _line(String text, {Color? color}) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: color == null ? _meta : _meta.copyWith(color: color),
      );

  // Le tableau

  Widget _table() {
    final requesters = item.requesters.join(', ');
    return Row(
      children: [
        _poster(),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(),
              if (item.isPlaying)
                _line(storagePlayingText(item), color: AppColors.success)
              else if (item.isShow)
                _line(storageEpisodes(item.episodeCount)),
            ],
          ),
        ),
        const SizedBox(width: StorageColumns.gap),
        _cell(
          StorageSortKey.size,
          Text(
            formatBytes(item.size),
            maxLines: 1,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.body,
              fontWeight: FontWeight.w600,
              height: 1.35,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(width: StorageColumns.gap),
        _cell(
          StorageSortKey.lastPlayed,
          _dated(
            storageWatchedText(item),
            item.lastPlayedAt,
          ),
        ),
        const SizedBox(width: StorageColumns.gap),
        _cell(
          StorageSortKey.requested,
          !requestsAvailable
              ? _dated('—', null)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _dated(storageRequestedText(item), item.requestedAt),
                    if (requesters.isNotEmpty)
                      _line(tr('par {0}', [requesters]),
                          color: AppColors.textMuted),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _cell(StorageSortKey key, Widget child) => SizedBox(
        width: columns.widthOf(key),
        child: Align(alignment: Alignment.centerRight, child: child),
      );

  /// Une date relative, l'exacte en infobulle.
  Widget _dated(String text, DateTime? date) {
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: _meta.copyWith(
        color: date == null ? AppColors.textMuted : AppColors.textSecondary,
        fontSize: AppType.subhead,
      ),
    );
    return date == null
        ? label
        : Tooltip(
            message: storageExactDate(date),
            triggerMode: TooltipTriggerMode.manual,
            child: label,
          );
  }

  // Les lignes d'un écran étroit

  Widget _compact() {
    final size = [
      formatBytes(item.size),
      if (item.isShow) storageEpisodes(item.episodeCount),
    ].join(' · ');
    final watched = item.isPlaying
        ? storagePlayingText(item)
        : storageWatchedSentence(item);
    final watchedColor = item.isPlaying ? AppColors.success : null;
    final requested = requestsAvailable ? storageRequestedSentence(item) : '';
    return Row(
      children: [
        _poster(),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(),
              _line(size),
              if (columns.form == StorageRowForm.twoLines)
                _exact(
                  _line(
                    [
                      watched,
                      if (requested.isNotEmpty) requested,
                    ].join(' · '),
                    color: watchedColor,
                  ),
                  played: item.lastPlayedAt,
                  asked: requestsAvailable ? item.requestedAt : null,
                )
              else ...[
                _exact(
                  _line(watched, color: watchedColor),
                  played: item.lastPlayedAt,
                ),
                _exact(
                  _line(requested),
                  asked: requestsAvailable ? item.requestedAt : null,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Les dates exactes au survol d'une souris. Pas à l'appui long : il coche
  /// la ligne, et le détail les donne au doigt.
  Widget _exact(Widget line, {DateTime? played, DateTime? asked}) {
    final message = [
      if (played != null)
        tr('{0} : {1}', [tr('Regardé'), storageExactDate(played)]),
      if (asked != null)
        tr('{0} : {1}', [tr('Demandé'), storageExactDate(asked)]),
    ].join('\n');
    if (message.isEmpty) return line;
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.manual,
      child: line,
    );
  }
}
