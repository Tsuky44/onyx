import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_focus.dart';
import '../widgets/other_devices_group.dart';
import '../widgets/settings_ui.dart';
import 'account_controller.dart';
import 'account_parts.dart';
import 'device_kind.dart';
import 'device_timeline.dart';

/// Demande, puis déconnecte [group]. Un refus laisse la sélection comme elle
/// est ; l'appelant la vide s'il l'avait faite lui-même.
Future<bool> confirmAndRevoke(
  BuildContext context,
  AccountController controller,
  List<ConnectedDevice> group,
) async {
  if (group.isEmpty) return false;
  final everyOther =
      group.length > 1 && group.length == controller.others.length;
  final confirmed = await confirmSettingsAction(
    context,
    title: group.length == 1
        ? tr('Déconnecter {0} ?', [group.single.displayName])
        : everyOther
            ? tr('Déconnecter les autres appareils ?')
            : tr('Déconnecter {0} appareils ?', [group.length]),
    message: group.length == 1
        ? tr('Cet appareil devra se reconnecter pour accéder au serveur. '
            'Une lecture en cours s’arrêtera.')
        : everyOther
            ? tr(
                '{0} appareil{1} devront se reconnecter. Celui-ci reste '
                'connecté.',
                [group.length, 's'])
            : tr('Ils devront se reconnecter pour accéder au serveur. '
                'Une lecture en cours s’arrêtera.'),
    confirmLabel: everyOther ? tr('Tout déconnecter') : tr('Déconnecter'),
  );
  if (!confirmed || !context.mounted) return false;
  final failed = await controller.revoke(group);
  if (!context.mounted) return true;
  if (failed.isNotEmpty) {
    showSettingsSnack(
      context,
      trPlural(failed.length, '{0} appareil n’a pas pu être déconnecté.',
          '{0} appareils n’ont pas pu être déconnectés.'),
      error: true,
    );
  } else {
    showSettingsSnack(
      context,
      group.length == 1
          ? tr('{0} déconnecté.', [group.single.displayName])
          : tr('{0} appareils déconnectés.', [group.length]),
    );
  }
  return true;
}

/// « Mes appareils » : les familles, la frise, la liste, et en bas de quoi
/// déconnecter la sélection ou tout le reste.
class AccountDevicesCard extends StatefulWidget {
  const AccountDevicesCard({
    super.key,
    required this.controller,
    required this.bounded,
    this.compact = false,
    this.tv = false,
  });

  final AccountController controller;

  /// La carte a une hauteur donnée, et sa liste la remplit. Sinon elle prend la
  /// sienne, et « Afficher plus » déroule la suite : au doigt, une liste qui
  /// défile dans une page qui défile retient le geste.
  final bool bounded;
  final bool compact;
  final bool tv;

  /// La hauteur sous laquelle la liste ne montrerait plus trois lignes.
  static const double boundedMinHeight = 440;

  /// Les appareils montrés d'emblée quand la liste ne défile pas.
  static const int shown = 6;

  @override
  State<AccountDevicesCard> createState() => _AccountDevicesCardState();
}

class _AccountDevicesCardState extends State<AccountDevicesCard> {
  bool _everything = false;

  AccountController get _controller => widget.controller;

  Future<void> _revokeAll() async {
    _controller.selectEverywhere(_controller.others);
    final done =
        await confirmAndRevoke(context, _controller, _controller.others);
    if (!done) _controller.clearSelection();
  }

  @override
  Widget build(BuildContext context) {
    final devices = _controller.devices.value;
    final error = _controller.devices.error;
    final gap = SizedBox(height: widget.tv ? 8 : 12);
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, devices?.length),
          if (devices == null) ...[
            if (error != null)
              SettingsEmptyNote(error, icon: Icons.error_outline)
            else
              const SettingsLoading(),
          ] else if (devices.isEmpty)
            SettingsEmptyNote(tr('Aucun appareil.'))
          else ...[
            gap,
            _KindFilter(controller: _controller),
            SizedBox(height: widget.tv ? 4 : 8),
            DeviceTimeline(
              controller: _controller,
              height: widget.tv
                  ? 84
                  : widget.compact
                      ? 118
                      : 116,
              dot: widget.compact
                  ? 18
                  : widget.tv
                      ? 22
                      : 25,
              compact: widget.compact,
            ),
            const SizedBox(height: 8),
            if (widget.bounded) Expanded(child: _list()) else _list(),
            const Divider(
                height: 13, thickness: 1, color: AppColors.surfaceHover),
            _ActionBar(
              controller: _controller,
              compact: widget.compact,
              note: error,
              onRevokeAll: _revokeAll,
            ),
          ],
        ],
      ),
    );
  }

  Widget _header(BuildContext context, int? count) => Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    tr('Mes appareils'),
                    style: const TextStyle(
                      fontSize: AppType.callout,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (count != null)
                    Text(
                      trPlural(count, '{0} connecté', '{0} connectés'),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.subhead,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (AddDevice.isPossible(context))
            AccountButton(
              label: tr('Ajouter'),
              icon: Icons.add_rounded,
              onPressed: () => AddDevice.open(context),
            ),
        ],
      );

  Widget _list() => LayoutBuilder(builder: (context, constraints) {
        final all = _controller.shown;
        final columns = constraints.maxWidth >= 560 ? 2 : 1;
        final lines = (all.length / columns).ceil();
        if (!widget.bounded) {
          final few = (AccountDevicesCard.shown / columns).ceil();
          final shown = _everything ? lines : math.min(few, lines);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < shown; i++) _line(all, i, columns),
              if (lines > few) _more(all.length - few * columns),
            ],
          );
        }
        final extent = MediaQuery.textScalerOf(context).scale(38) + 6;
        if (widget.tv && !_everything) {
          // À la télécommande, traverser toute la liste séparerait du bouton du
          // bas : on montre ce qui tient, la suite se demande.
          final room = constraints.maxHeight;
          final fits = lines * extent <= room;
          final shown = fits
              ? lines
              : math.max(0, ((room - _moreHeight) / extent).floor());
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < shown; i++)
                SizedBox(height: extent, child: _line(all, i, columns)),
              if (!fits) _more(all.length - shown * columns),
            ],
          );
        }
        return ListView.builder(
          primary: false,
          padding: const EdgeInsets.only(right: 10),
          itemCount: lines + (widget.tv ? 1 : 0),
          itemBuilder: (context, i) =>
              i == lines ? _more(0) : _line(all, i, columns),
        );
      });

  static const double _moreHeight = 48;

  Widget _line(List<ConnectedDevice> all, int index, int columns) {
    final start = index * columns;
    return Row(children: [
      for (var i = start; i < start + columns; i++) ...[
        if (i > start) const SizedBox(width: 12),
        Expanded(
          child: i < all.length
              ? _DeviceRow(
                  key: ValueKey(all[i].id),
                  controller: _controller,
                  device: all[i],
                  dense: widget.bounded,
                )
              : const SizedBox.shrink(),
        ),
      ],
    ]);
  }

  Widget _more(int hidden) => SizedBox(
        height: _moreHeight,
        child: Center(
          child: TvFocusable(
            onSelect: _toggleEverything,
            focusScale: 1,
            child: TextButton(
              onPressed: _toggleEverything,
              child: Text(_everything
                  ? tr('Afficher moins')
                  : tr('Afficher plus ({0})', [hidden])),
            ),
          ),
        ),
      );

  void _toggleEverything() => setState(() => _everything = !_everything);
}

/// Les familles présentes, avec leur nombre ; en choisir une ne montre plus
/// qu'elle, sur la frise et dans la liste.
class _KindFilter extends StatelessWidget {
  const _KindFilter({required this.controller});
  final AccountController controller;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final kind in DeviceKind.values)
            if (controller.countOf(kind) case final count when count > 0)
              _chip(context, kind, count),
        ],
      );

  Widget _chip(BuildContext context, DeviceKind kind, int count) {
    final on = controller.kind == kind;
    void toggle() => controller.toggleKind(kind);
    return Semantics(
      button: true,
      selected: on,
      label: '${kind.plural}, $count',
      excludeSemantics: true,
      onTap: toggle,
      child: TvFocusable(
        onSelect: toggle,
        focusScale: 1,
        borderRadius: BorderRadius.circular(999),
        child: Material(
          color: on ? AppColors.statsUnlit : AppColors.surfaceElevated,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(kind.icon, size: 15, color: kind.color),
                const SizedBox(width: 7),
                Text.rich(
                  TextSpan(text: '${kind.plural} ', children: [
                    TextSpan(
                      text: '$count',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ]),
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    super.key,
    required this.controller,
    required this.device,
    required this.dense,
  });

  final AccountController controller;
  final ConnectedDevice device;
  final bool dense;

  Future<void> _revoke(BuildContext context) =>
      confirmAndRevoke(context, controller, [device]);

  @override
  Widget build(BuildContext context) {
    final mine = device.isCurrent;
    final selected = controller.isSelected(device);
    final kind = DeviceKind.of(device.client);
    final details = [
      if (device.client.isNotEmpty) device.client,
      device.isActiveNow
          ? tr('actif maintenant')
          : relativeTime(device.lastSeenAt),
      if (device.nowPlaying.isNotEmpty) '▶ ${device.nowPlaying}',
    ].join(' · ');
    void toggle() => controller.toggle([device]);

    final name = Semantics(
      button: !mine,
      checked: mine ? null : selected,
      label: [
        device.displayName,
        details,
        if (mine) tr('Cet appareil') else if (device.isRemote) tr('Distant'),
      ].join(', '),
      excludeSemantics: true,
      onTap: mine ? null : toggle,
      child: TvFocusable(
        enabled: !mine,
        onSelect: toggle,
        focusScale: 1,
        borderRadius: BorderRadius.circular(10),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: mine ? null : toggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 3, 6, 3),
            child: Row(children: [
              _Tick(on: selected, hidden: mine),
              const SizedBox(width: 10),
              Tooltip(
                message: device.address,
                child: Icon(kind.icon,
                    size: 20, color: mine ? AppColors.success : kind.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      device.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                      ),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );

    return MouseRegion(
      cursor: mine ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => controller.hover(device),
      onExit: (_) => controller.unhover(device),
      child: AnimatedContainer(
        duration: AppMotion.fade(context, AppMotion.micro),
        constraints: BoxConstraints(minHeight: dense ? 42 : 48),
        margin: const EdgeInsets.symmetric(vertical: 1),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.16)
              : Colors.white.withValues(
                  alpha: controller.hovered == device.id ? 0.06 : 0),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          Expanded(child: name),
          if (mine)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SettingsPill(tr('Cet appareil'), color: AppColors.primary),
            )
          else ...[
            if (device.isRemote)
              SettingsPill(tr('Distant'), color: AppColors.warning),
            SizedBox(
              width: 42,
              height: 40,
              child: controller.isRevokingDevice(device)
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TvFocusable(
                      onSelect: () => _revoke(context),
                      focusScale: 1,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: tr('Déconnecter cet appareil'),
                        onPressed: controller.isRevoking
                            ? null
                            : () => _revoke(context),
                        icon: const Icon(Icons.logout_rounded,
                            size: 18, color: AppColors.textSecondary),
                      ),
                    ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.on, required this.hidden});
  final bool on;
  final bool hidden;

  @override
  Widget build(BuildContext context) => hidden
      ? const SizedBox(width: 18)
      : AnimatedContainer(
          duration: AppMotion.fade(context, AppMotion.micro),
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: on ? AppColors.primary : null,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: on ? AppColors.primary : AppColors.textMuted,
              width: 1.5,
            ),
          ),
          child: on
              ? const Icon(Icons.check_rounded,
                  size: 13, color: AppColors.onAccent)
              : null,
        );
}

/// Le bas de la carte : déconnecter tout le reste, ou la sélection en cours.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.controller,
    required this.compact,
    required this.note,
    required this.onRevokeAll,
  });

  final AccountController controller;
  final bool compact;

  /// Ce qui a échoué à la dernière lecture, la liste restant affichée.
  final String? note;
  final VoidCallback onRevokeAll;

  @override
  Widget build(BuildContext context) {
    final selected = controller.selected;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: controller.isRevoking
          ? Row(children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('Déconnexion…'))),
            ])
          : selected.isEmpty
              ? _idle()
              : _chosen(context, selected),
    );
  }

  Widget _idle() => Row(children: [
        Expanded(
          child: Text(
            note ??
                (compact
                    ? tr('Fermeture automatique après 90 jours.')
                    : tr('Une session inutilisée pendant 90 jours est fermée '
                        'automatiquement.')),
            style: TextStyle(
              color: note == null ? AppColors.textSecondary : AppColors.error,
              fontSize: AppType.subhead,
            ),
          ),
        ),
        if (controller.others.isNotEmpty) ...[
          const SizedBox(width: 10),
          AccountButton(
            label: tr('Déconnecter tout'),
            icon: Icons.logout_rounded,
            tone: AccountButtonTone.softDanger,
            onPressed: onRevokeAll,
          ),
        ],
      ]);

  Widget _chosen(BuildContext context, List<ConnectedDevice> selected) {
    void revoke() => confirmAndRevoke(context, controller, selected);
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              trPlural(selected.length, '{0} choisi', '{0} choisis'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              AccountButton(
                label: tr('Annuler'),
                onPressed: controller.clearSelection,
              ),
              AccountButton(
                label: compact || selected.length == 1
                    ? tr('Déconnecter')
                    : tr('Déconnecter {0} appareils', [selected.length]),
                tone: AccountButtonTone.danger,
                onPressed: revoke,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
