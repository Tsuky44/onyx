import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/list_assistant_services.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import 'list_assistant_service_editor.dart';
import 'list_assistant_service_parts.dart';
import 'settings_ui.dart';

/// Le classement des services de l'assistant (ADR
/// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services) : le service
/// principal en grand, ses relais en file dessous, et à part ceux qui ne
/// peuvent pas répondre (sans clé, ou éteints).
///
/// Chaque demande part chez le premier qui ne se repose pas : l'ordre affiché
/// est celui du serveur. On le change en glissant la poignée d'un service, ou
/// par les flèches de son panneau (télécommande, clavier, lecteur d'écran).
class ListAssistantRanking extends StatefulWidget {
  const ListAssistantRanking({
    super.key,
    required this.services,
    required this.status,
    required this.statusAt,
    required this.canRank,
    required this.busy,
    required this.onReorder,
    required this.onEnable,
    required this.onTest,
    required this.onListModels,
    required this.onSave,
    required this.onClearKey,
    required this.onRestOver,
  });

  /// Tous les services, dans l'ordre du serveur.
  final List<ListAssistantService> services;

  /// L'état en direct ; null tant qu'il n'est pas lu, et pour un serveur
  /// d'avant le classement.
  final ListAssistantStatus? status;

  /// Quand [status] a été lu : ses repos se comptent depuis là.
  final DateTime? statusAt;

  /// Faux pour un serveur d'avant le classement : il n'a qu'un service à la
  /// fois, sans ordre à changer.
  final bool canRank;

  /// Vrai pendant qu'un réglage de la carte s'enregistre.
  final bool busy;

  /// Le nouvel ordre de tous les services.
  final ValueChanged<List<ListAssistantProvider>> onReorder;
  final void Function(ListAssistantProvider provider, bool enabled) onEnable;
  final Future<ListAssistantTest?> Function(
      ListAssistantProvider provider, String apiKey, String model) onTest;
  final Future<ListAssistantTest?> Function(ListAssistantProvider provider)
      onListModels;
  final Future<bool> Function(
      ListAssistantProvider provider, String? apiKey, String model) onSave;
  final Future<void> Function(ListAssistantProvider provider) onClearKey;

  /// Le repos d'un service vient de finir : l'état est à relire.
  final VoidCallback onRestOver;

  @override
  State<ListAssistantRanking> createState() => _ListAssistantRankingState();
}

class _ListAssistantRankingState extends State<ListAssistantRanking> {
  /// La place de chaque service à l'écran, pour savoir où tombe un glissé.
  final Map<ListAssistantProvider, GlobalKey> _rows = {
    for (final p in ListAssistantProvider.values) p: GlobalKey(),
  };

  /// Le formulaire d'un service garde ce qu'on y a tapé quand il change de
  /// rang.
  final Map<ListAssistantProvider, GlobalKey> _editors = {
    for (final p in ListAssistantProvider.values) p: GlobalKey(),
  };

  /// Les services dont le panneau est ouvert, hors du principal qui l'est
  /// toujours.
  final Set<ListAssistantProvider> _open = {};

  ListAssistantProvider? _dragged;

  /// Où le service glissé se poserait, parmi les autres services classés.
  int? _slot;

  /// Classé : allumé, et avec ce qu'il lui faut pour répondre.
  static bool _isRanked(ListAssistantService s) => s.enabled && s.configured;

  List<ListAssistantService> get _ranked => [
        for (final s in widget.services)
          if (_isRanked(s)) s,
      ];

  bool get _canDrag => widget.canRank && !widget.busy && _ranked.length > 1;

  bool get _inDefaultOrder {
    const order = ListAssistantService.defaultOrder;
    if (widget.services.length != order.length) return false;
    for (var i = 0; i < order.length; i++) {
      if (widget.services[i].provider != order[i]) return false;
    }
    return true;
  }

  void _dragTo(Offset pointer) {
    final dragged = _dragged;
    if (dragged == null) return;
    var slot = 0;
    for (final s in _ranked) {
      if (s.provider == dragged) continue;
      final box = _rows[s.provider]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final middle = box.localToGlobal(box.size.center(Offset.zero)).dy;
      if (pointer.dy > middle) slot++;
    }
    if (slot != _slot) setState(() => _slot = slot);
  }

  void _drop() {
    final dragged = _dragged;
    final slot = _slot;
    setState(() {
      _dragged = null;
      _slot = null;
    });
    if (dragged != null && slot != null) _place(dragged, slot);
  }

  void _cancelDrag() {
    if (_dragged == null) return;
    setState(() {
      _dragged = null;
      _slot = null;
    });
  }

  /// Pose [provider] au rang [slot] parmi les autres services classés. Ceux
  /// qui ne le sont pas gardent leur place dans l'ordre du serveur : un
  /// service réglé plus tard retrouve le rang qu'on lui avait laissé.
  void _place(ListAssistantProvider provider, int slot) {
    final ranked = [for (final s in _ranked) s.provider];
    final from = ranked.indexOf(provider);
    if (from < 0) return;
    ranked.removeAt(from);
    final at = slot < 0
        ? 0
        : slot > ranked.length
            ? ranked.length
            : slot;
    if (at == from) return;
    ranked.insert(at, provider);
    var next = 0;
    widget.onReorder([
      for (final s in widget.services)
        if (_isRanked(s)) ranked[next++] else s.provider,
    ]);
  }

  void _toggle(ListAssistantProvider provider) => setState(() {
        if (!_open.remove(provider)) _open.add(provider);
      });

  ListAssistantServiceStatus? _statusOf(ListAssistantProvider provider) =>
      widget.status?.of(provider);

  /// La fin du repos de ce service, d'après le dernier état lu.
  DateTime? _restEnd(ListAssistantServiceStatus? status) {
    final at = widget.statusAt;
    if (status == null ||
        at == null ||
        status.state != ListAssistantServiceState.resting) {
      return null;
    }
    return at.add(status.retryAfter);
  }

  Widget _pill(ListAssistantService service) {
    final status = _statusOf(service.provider);
    // Un repos se dit en une longue pastille (« Quota atteint · reprise dans
    // 12 min ») : sur un téléphone étroit elle rétrécit au lieu de déborder.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: ListAssistantStatePill(
        service: service,
        status: status,
        until: _restEnd(status),
        onOver: widget.onRestOver,
      ),
    );
  }

  Widget _grip(ListAssistantProvider provider) => MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => setState(() {
            _dragged = provider;
            _slot = null;
          }),
          onVerticalDragUpdate: (details) => _dragTo(details.globalPosition),
          onVerticalDragEnd: (_) => _drop(),
          onVerticalDragCancel: _cancelDrag,
          child: Tooltip(
            message: tr('Glisser pour reclasser'),
            child: const SizedBox(
              width: 30,
              height: 40,
              child: Icon(Icons.drag_indicator_rounded,
                  size: 18, color: AppColors.textMuted),
            ),
          ),
        ),
      );

  /// Ce qu'un service a servi, ses commandes de rang, et son formulaire.
  Widget _details(ListAssistantService service, {int? rank, int count = 0}) {
    final provider = service.provider;
    final status = _statusOf(provider);
    final at = rank;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (status != null) ...[
          ListAssistantServiceStats(status: status, provider: provider),
          const SizedBox(height: 12),
        ],
        if (widget.canRank)
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Utiliser ce service'),
                  style: const TextStyle(
                    fontSize: AppType.body,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (at != null && count > 1) ...[
                IconButton(
                  onPressed: widget.busy || at == 0
                      ? null
                      : () => _place(provider, at - 1),
                  tooltip: tr('Monter dans le classement'),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                ),
                IconButton(
                  onPressed: widget.busy || at >= count - 1
                      ? null
                      : () => _place(provider, at + 1),
                  tooltip: tr('Descendre dans le classement'),
                  icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                ),
              ],
              Switch(
                value: service.enabled,
                onChanged: widget.busy
                    ? null
                    : (value) => widget.onEnable(provider, value),
              ),
            ],
          ),
        const SizedBox(height: 8),
        ListAssistantServiceEditor(
          key: _editors[provider],
          service: service,
          busy: widget.busy,
          onTest: (apiKey, model) => widget.onTest(provider, apiKey, model),
          onListModels: () => widget.onListModels(provider),
          onSave: (apiKey, model) => widget.onSave(provider, apiKey, model),
          onClearKey: () => widget.onClearKey(provider),
        ),
      ],
    );
  }

  /// Le filet qui dit où le service glissé se posera, sans déplacer la ligne.
  Widget _marked(Widget child, {required bool before, required bool after}) {
    if (!before && !after) return child;
    const mark = BorderSide(color: AppColors.focus, width: 2);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(
          top: before ? mark : BorderSide.none,
          bottom: after ? mark : BorderSide.none,
        ),
      ),
      child: child,
    );
  }

  Widget _principal(ListAssistantService service, int count) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (_canDrag) _grip(service.provider),
              Expanded(
                child: Text(
                  tr('Service principal').toUpperCase(),
                  style: const TextStyle(
                    fontSize: AppType.caption,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            service.provider.label,
            style: const TextStyle(
              fontSize: AppType.headline,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            listAssistantServiceLine(service, _statusOf(service.provider)),
            style: const TextStyle(
              fontSize: AppType.subhead,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: _pill(service)),
          const SizedBox(height: 12),
          _details(service, rank: 0, count: count),
        ],
      ),
    );
  }

  /// Une ligne repliée : un relais avec son rang, ou un service à part.
  Widget _row(ListAssistantService service, {int? rank, int count = 0}) {
    final provider = service.provider;
    final open = _open.contains(provider);
    final at = rank;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (at != null && _canDrag) _grip(provider),
            Expanded(
              child: InkWell(
                onTap: () => _toggle(provider),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  child: LayoutBuilder(builder: (context, constraints) {
                    // Une pastille d'état est longue (« Quota atteint ·
                    // reprise dans 12 min ») : à l'étroit elle passe sous le
                    // nom au lieu de l'écraser.
                    final narrow = constraints.maxWidth < 430;
                    return Row(
                      children: [
                        if (at != null) ...[
                          ListAssistantRankBadge(at + 1),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                provider.label,
                                style: const TextStyle(
                                  fontSize: AppType.body,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                listAssistantServiceLine(
                                    service, _statusOf(provider)),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: AppType.footnote,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (narrow) ...[
                                const SizedBox(height: 6),
                                _pill(service),
                              ],
                            ],
                          ),
                        ),
                        if (!narrow) ...[
                          const SizedBox(width: 8),
                          _pill(service),
                        ],
                        const SizedBox(width: 4),
                        Icon(
                          open
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 20,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
            child: _details(service, rank: rank, count: count),
          ),
      ],
    );
  }

  Widget _caption(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ranked = _ranked;
    final aside = [
      for (final s in widget.services)
        if (!_isRanked(s)) s,
    ];
    final dragged = _dragged;
    final slot = _slot;
    final from = dragged == null
        ? -1
        : ranked.indexWhere((s) => s.provider == dragged);
    // Le filet se pose devant la ligne qui occupe la place visée, ou sous la
    // dernière ; nulle part quand le service ne changerait pas de rang.
    var markBefore = -1;
    if (from >= 0 && slot != null && slot != from) {
      markBefore = slot < from ? slot : slot + 1;
    }
    final moving = markBefore >= 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ranked.isEmpty)
          SettingsBanner(tr('Aucun service ne peut répondre : réglez-en un '
              'ci-dessous, ou rallumez celui qui répond sans clé.')),
        for (var i = 0; i < ranked.length; i++) ...[
          if (i == 1)
            _caption(_canDrag
                ? tr('Relais, dans l’ordre · glissez la poignée pour '
                    'reclasser')
                : tr('Relais, dans l’ordre')),
          Opacity(
            opacity: ranked[i].provider == dragged ? 0.45 : 1,
            child: _marked(
              KeyedSubtree(
                key: _rows[ranked[i].provider],
                child: i == 0
                    ? _principal(ranked[i], ranked.length)
                    : _row(ranked[i], rank: i, count: ranked.length),
              ),
              before: i == markBefore,
              after: moving &&
                  markBefore >= ranked.length &&
                  i == ranked.length - 1,
            ),
          ),
        ],
        if (aside.isNotEmpty) ...[
          _caption(tr('Sans clé ou éteints, donc ignorés')),
          for (final service in aside) _row(service),
        ],
        if (widget.canRank && !_inDefaultOrder)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed:
                  widget.busy
                  ? null
                  : () => widget.onReorder(ListAssistantService.defaultOrder),
              child: Text(tr('Rétablir l’ordre conseillé')),
            ),
          ),
      ],
    );
  }
}
