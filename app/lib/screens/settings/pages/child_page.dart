import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../models/remote_control.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_icons.dart';
import '../../../utils/on_screen.dart';
import '../../../widgets/global/remote_device_info.dart';
import '../../../widgets/global/remote_tv_picker.dart' show remoteTargetStatus;
import '../../remote/remote_control_screen.dart';
import '../widgets/admin_prompts.dart';
import '../widgets/child/child_title_picker.dart';
import '../widgets/child/child_titles_group.dart';
import '../widgets/child/child_view_group.dart';
import '../widgets/child/screen_rules_group.dart';
import '../widgets/child/screen_time_card.dart';
import '../widgets/history_tile.dart';
import '../widgets/settings_ui.dart';

/// Tout ce qu'un parent règle et suit pour un enfant : son temps d'écran, ce
/// qu'il voit, ses appareils, les titres choisis pour lui et ce qu'il a regardé
/// (ADR 2026-12-18-fytroz-la-page-de-l-enfant).
class ChildSettingsPage extends StatefulWidget {
  const ChildSettingsPage({super.key, required this.child});

  final AccountRef child;

  @override
  State<ChildSettingsPage> createState() => _ChildSettingsPageState();
}

class _ChildSettingsPageState extends State<ChildSettingsPage>
    with OnScreenState {
  /// Le temps qui reste baisse pendant que l'enfant regarde : la page le suit
  /// tant qu'on la voit.
  static const _refreshEvery = Duration(seconds: 30);

  ChildPage? _page;
  List<RemoteDevice> _devices = const [];
  String? _error;
  bool _busy = false;
  Timer? _timer;

  /// Compte les réglages envoyés : une lecture partie avant l'un d'eux
  /// rapporterait l'état d'avant.
  int _changes = 0;

  @override
  void didChangeOnScreen(bool onScreen) {
    _timer?.cancel();
    _timer = null;
    if (!onScreen) return;
    _timer = Timer.periodic(_refreshEvery, (_) => _load());
    WidgetsBinding.instance
        .addPostFrameCallback((_) => mounted ? _load() : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final api = context.read<ApiClient>();
    final changes = _changes;
    unawaited(_loadDevices(api));
    try {
      final page = await api.getChildPage(widget.child.id);
      if (!mounted || changes != _changes) return;
      setState(() {
        _page = page;
        _error = null;
      });
    } catch (e) {
      debugPrint('ChildSettingsPage: $e');
      if (!mounted) return;
      setState(() => _error = settingsErrorText(
          e,
          tr('Impossible de charger la page de {0}.',
              [widget.child.username])));
    }
  }

  Future<void> _loadDevices(ApiClient api) async {
    try {
      final devices = await api.listRemoteDevices(children: true);
      if (!mounted) return;
      setState(() => _devices = [
            for (final device in devices)
              if (device.child?.id == widget.child.id) device,
          ]);
    } catch (e) {
      // Le reste de la page n'en dépend pas : le groupe garde ce qu'il montrait.
      debugPrint('ChildSettingsPage: devices: $e');
    }
  }

  /// Envoie un réglage et montre la page que le serveur rend.
  Future<void> _apply(Future<ChildPage> Function(ApiClient api) change) async {
    if (_busy) return;
    final api = context.read<ApiClient>();
    _changes++;
    setState(() => _busy = true);
    try {
      final page = await change(api);
      if (mounted) setState(() => _page = page);
    } catch (e) {
      if (mounted) showSettingsSnack(context, adminErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _id => widget.child.id;

  Future<void> _give(int minutes) =>
      _apply((api) => api.giveChildTime(_id, minutes));

  Future<void> _clear(ChildTitle title) => _apply((api) async {
        await api.setTitleForChild(title.media.id, _id, mark: null);
        return api.getChildPage(_id);
      });

  /// Cherche des titres et les coche, sans ouvrir leurs fiches. La page suit
  /// derrière le panneau, case par case.
  Future<void> _pickTitles(BuildContext anchor, List<ChildTitle> titles) {
    final api = context.read<ApiClient>();
    return showChildTitlePicker(
      context,
      anchor: anchor,
      child: widget.child,
      titles: titles,
      onMark: (media, mark) async {
        await api.setTitleForChild(media.id, _id, mark: mark);
        _changes++;
        if (mounted) unawaited(_load());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return SettingsPage(
      title: widget.child.username,
      description: tr('Ce que {0} peut regarder, et combien de temps.',
          [widget.child.username]),
      maxWidth: SettingsPage.cardsMaxWidth,
      fill: true,
      inlineDescription: true,
      onRefresh: _load,
      children: [
        if (page == null)
          _error == null
              ? const SettingsLoading()
              : SettingsEmptyNote(_error!, icon: Icons.error_outline)
        else
          SettingsCardColumns(
            minColumnWidth: SettingsPage.userColumnMinWidth,
            columns: [
              [
                ScreenTimeCard(
                  time: page.screenTime,
                  onGive: _busy ? null : _give,
                ),
                ScreenRulesGroup(
                  rules: page.screenTime.rules,
                  onChanged: _busy
                      ? null
                      : (rules) =>
                          _apply((api) => api.setChildScreenTime(_id, rules)),
                ),
              ],
              [
                ChildViewGroup(
                  page: page,
                  onChanged: _busy
                      ? null
                      : (maxAge, selectionOnly) => _apply((api) =>
                          api.setChildView(_id,
                              maxAge: maxAge, selectionOnly: selectionOnly)),
                ),
                for (final hidden in const [false, true])
                  ChildTitlesGroup(
                    titles: page.titles,
                    hidden: hidden,
                    onClear: _busy ? null : _clear,
                    onAdd: _busy
                        ? null
                        : (anchor) => _pickTitles(anchor, page.titles),
                  ),
              ],
              [
                if (_devices.isNotEmpty) _devicesGroup(),
                _historyGroup(page),
              ],
            ],
          ),
      ],
    );
  }

  Widget _devicesGroup() => SettingsGroup(
        icon: AppIcons.devices,
        title: tr('Appareils'),
        subtitle: tr('Touchez un appareil ouvert pour le piloter'),
        children: [
          for (final device in _devices)
            SettingsTile(
              icon: remoteDeviceIcon(device),
              title: remoteDeviceName(device),
              subtitle: device.reachable
                  ? remoteTargetStatus(device, connected: false)
                  : tr('Onyx n’y est pas ouvert'),
              onTap: device.reachable
                  ? () => openRemoteControl(
                        Navigator.of(context, rootNavigator: true),
                        api: context.read<ApiClient>(),
                        device: device,
                      )
                  : null,
            ),
        ],
      );

  Widget _historyGroup(ChildPage page) => SettingsGroup(
        icon: AppIcons.replay,
        title: tr('Vu récemment'),
        children: [
          if (page.history.isEmpty)
            SettingsEmptyNote(tr('Rien pour l’instant.'))
          else
            for (final entry in page.history.take(12))
              HistoryTile(entry, showUser: false),
        ],
      );
}
