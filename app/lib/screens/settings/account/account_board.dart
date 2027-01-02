import 'package:material_ui/material_ui.dart';

import '../../../tv/tv_mode.dart';
import '../widgets/account_profile_card.dart';
import '../widgets/settings_fill_grid.dart';
import '../widgets/settings_ui.dart';
import 'account_cards.dart';
import 'account_controller.dart';
import 'account_devices_card.dart';
import 'account_rights.dart';

enum _Card {
  profile,
  todo,
  devices,
  security,
  emby,
  notices,
  rights,
  shares,
  session,
  menu,
}

class _Layout {
  const _Layout(this.columns, this.rows, this.places);
  final List<double> columns;

  /// La part de chaque rangée dans la hauteur qui reste ; zéro : sa hauteur à
  /// elle.
  final List<double> rows;
  final Map<_Card, GridArea> places;

  static const desktop = _Layout([
    1,
    1,
    .95,
  ], [
    0,
    1,
    1,
    1,
    0,
  ], {
    _Card.profile: GridArea(0, 2, 0, 1),
    _Card.todo: GridArea(2, 3, 0, 1),
    _Card.devices: GridArea(0, 2, 1, 4),
    _Card.security: GridArea(2, 3, 1, 2),
    _Card.emby: GridArea(2, 3, 2, 3),
    _Card.notices: GridArea(2, 3, 3, 4),
    _Card.rights: GridArea(0, 1, 4, 5),
    _Card.shares: GridArea(1, 2, 4, 5),
    _Card.session: GridArea(2, 3, 4, 5),
  });

  static const tv = _Layout([
    1.8,
    1,
  ], [
    0,
    1,
  ], {
    _Card.profile: GridArea(0, 1, 0, 1),
    _Card.todo: GridArea(1, 2, 0, 1),
    _Card.devices: GridArea(0, 1, 1, 2),
    _Card.menu: GridArea(1, 2, 1, 2),
  });

  static const tablet = _Layout([
    1,
    1,
  ], [
    0,
    0,
    1,
    0,
    0,
    0,
  ], {
    _Card.profile: GridArea(0, 2, 0, 1),
    _Card.todo: GridArea(0, 2, 1, 2),
    _Card.devices: GridArea(0, 2, 2, 3),
    _Card.security: GridArea(0, 1, 3, 4),
    _Card.emby: GridArea(1, 2, 3, 4),
    _Card.notices: GridArea(0, 1, 4, 5),
    _Card.shares: GridArea(1, 2, 4, 5),
    _Card.rights: GridArea(0, 1, 5, 6),
    _Card.session: GridArea(1, 2, 5, 6),
  });

  static const phone = _Layout([
    1,
  ], [
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
  ], {
    _Card.profile: GridArea(0, 1, 0, 1),
    _Card.todo: GridArea(0, 1, 1, 2),
    _Card.devices: GridArea(0, 1, 2, 3),
    _Card.security: GridArea(0, 1, 3, 4),
    _Card.notices: GridArea(0, 1, 4, 5),
    _Card.emby: GridArea(0, 1, 5, 6),
    _Card.shares: GridArea(0, 1, 6, 7),
    _Card.rights: GridArea(0, 1, 7, 8),
    _Card.session: GridArea(0, 1, 8, 9),
  });

  static _Layout of(double width, {required bool tv}) {
    if (width < 640) return phone;
    if (tv) return _Layout.tv;
    return width < 940 ? tablet : desktop;
  }
}

/// Les cartes de « Mon compte », rangées pour remplir la place qu'on leur
/// donne. Quand elles n'y tiennent plus, la page défile.
class AccountBoard extends StatelessWidget {
  const AccountBoard({super.key, required this.controller});

  final AccountController controller;

  @override
  Widget build(BuildContext context) {
    final tv = TvScope.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      // Dans une page qui défile déjà, la hauteur est libre : chaque carte
      // prend la sienne.
      final bounded = constraints.hasBoundedHeight;
      final layout = _Layout.of(constraints.maxWidth, tv: tv);
      final fills = bounded && !identical(layout, _Layout.phone);
      final grid = SettingsDensity(
        gap: 0,
        child: SettingsFillGrid(
          columns: layout.columns,
          rows: layout.rows,
          gap: tv ? 10 : 12,
          minHeight: bounded ? constraints.maxHeight : 0,
          children: [
            for (final MapEntry(key: card, value: area)
                in layout.places.entries)
              SettingsFillCell(
                key: ValueKey(card),
                area: area,
                fixedMin: fills && card == _Card.devices
                    ? MediaQuery.textScalerOf(context)
                        .scale(AccountDevicesCard.boundedMinHeight)
                    : null,
                child: _card(card,
                    fills: fills,
                    compact: identical(layout, _Layout.phone),
                    tv: tv),
              ),
          ],
        ),
      );
      if (!bounded) return grid;
      final scroll = SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: grid,
      );
      return RefreshIndicator(onRefresh: controller.load, child: scroll);
    });
  }

  Widget _card(_Card card,
          {required bool fills, required bool compact, required bool tv}) =>
      switch (card) {
        _Card.profile => const AccountProfileCard(),
        _Card.todo => AccountTodoCard(controller: controller),
        _Card.devices => AccountDevicesCard(
            controller: controller,
            bounded: fills,
            compact: compact,
            tv: tv,
          ),
        _Card.security => AccountSecurityCard(controller: controller),
        _Card.emby => AccountEmbyCard(controller: controller),
        _Card.notices => const AccountNoticesCard(),
        _Card.rights => const AccountRightsCard(),
        _Card.shares => AccountSharesCard(controller: controller),
        _Card.session => const AccountSessionCard(),
        _Card.menu => AccountTvMenu(controller: controller),
      };
}
