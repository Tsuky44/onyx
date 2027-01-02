import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../models/tonight_answer.dart';
import '../../../providers/tonight_provider.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_icons.dart';
import 'settings_ui.dart';

/// Les trois interrupteurs des idées pour ce soir (ADR
/// 2026-12-28-fytroz-couper-les-idees-du-soir) : celui du compte, celui d'un
/// compte vu par l'administration, et celui du serveur.

/// La ligne de « Mon compte », à ne poser que si [isShown].
class AccountTonightTile extends StatefulWidget {
  const AccountTonightTile({super.key});

  /// Faux sur un serveur qui ne sait pas les couper.
  static bool isShown(BuildContext context) =>
      context.select<TonightProvider?, bool>(
          (tonight) => tonight?.canTurnOff ?? false);

  @override
  State<AccountTonightTile> createState() => _AccountTonightTileState();
}

class _AccountTonightTileState extends State<AccountTonightTile> {
  bool _saving = false;

  Future<void> _change(TonightProvider tonight, bool enabled) async {
    setState(() => _saving = true);
    try {
      await tonight.setEnabled(enabled);
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Enregistrement impossible.')),
            error: true);
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final tonight = Provider.of<TonightProvider?>(context);
    if (tonight == null || !tonight.canTurnOff) return const SizedBox.shrink();
    final off = tonight.off;
    final mine = off == null || off == TonightOff.self;
    return SettingsSwitchTile(
      dense: true,
      title: tr('Idées pour ce soir'),
      subtitle: switch (off) {
        null => tr('Sur l’accueil et parfois en notification'),
        TonightOff.self =>
          tr('Désactivées : ni sur l’accueil, ni en notification.'),
        TonightOff.admin =>
          tr('Un administrateur les a désactivées pour votre compte.'),
        TonightOff.server => tr('Désactivées pour tout le serveur.'),
      },
      value: off == null,
      onChanged: mine && !_saving ? (value) => _change(tonight, value) : null,
    );
  }
}

/// Dans la fiche d'un compte, côté administration : le même interrupteur que
/// celui que la personne voit chez elle, et qui l'a coupé.
class UserTonightCard extends StatelessWidget {
  const UserTonightCard({
    super.key,
    required this.user,
    required this.editable,
    required this.onToggle,
  });

  final User user;
  final bool editable;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    if (!user.supportsTonightChoice) return const SizedBox.shrink();
    return SettingsGroup(
      children: [
        UserTonightTile(user: user, editable: editable, onToggle: onToggle),
      ],
    );
  }
}

/// La ligne de [UserTonightCard], pour la fiche d'un téléphone qui la range
/// avec les autres actions du compte. À ne montrer que si
/// [User.supportsTonightChoice].
class UserTonightTile extends StatelessWidget {
  const UserTonightTile({
    super.key,
    required this.user,
    required this.editable,
    required this.onToggle,
  });

  final User user;
  final bool editable;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final server =
        Provider.of<TonightProvider?>(context)?.off == TonightOff.server;
    return SettingsSwitchTile(
      icon: AppIcons.moon,
      title: tr('Idées pour ce soir'),
      subtitle: server
          ? tr('Désactivées pour tout le serveur.')
          : switch (user.tonightOff) {
              TonightOff.self => tr('Désactivées par {0}.', [user.username]),
              TonightOff.admin || TonightOff.server => tr(
                  'Désactivées par un administrateur : {0} ne peut pas les '
                  'remettre.',
                  [user.username]),
              null => tr('{0} peut aussi les désactiver dans son compte.',
                  [user.username]),
            },
      value: !server && user.tonightOff == null,
      onChanged: editable && !server ? (_) => onToggle() : null,
    );
  }
}

/// Dans Administration > Serveur : pour tous les comptes d'un coup.
class ServerTonightGroup extends StatefulWidget {
  const ServerTonightGroup({super.key});

  @override
  State<ServerTonightGroup> createState() => _ServerTonightGroupState();
}

class _ServerTonightGroupState extends State<ServerTonightGroup> {
  /// Nul tant que le serveur n'a pas répondu.
  bool? _enabled;
  bool _supported = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final settings = await context.read<ApiClient>().getServerSettings();
      if (!mounted) return;
      setState(() {
        _enabled = settings.tonightEnabled;
        _supported = settings.tonightEnabled != null;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error =
          settingsErrorText(e, tr('Réglage indisponible sur ce serveur.')));
    }
  }

  Future<void> _save(bool value) async {
    final previous = _enabled;
    final tonight = Provider.of<TonightProvider?>(context, listen: false);
    setState(() {
      _enabled = value;
      _saving = true;
    });
    try {
      final saved = await context
          .read<ApiClient>()
          .updateServerSettings(tonightEnabled: value);
      // L'accueil de cet appareil suit sans attendre son prochain passage.
      tonight?.load();
      if (mounted) setState(() => _enabled = saved.tonightEnabled);
    } catch (e) {
      if (mounted) {
        setState(() => _enabled = previous);
        showSettingsSnack(
            context, settingsErrorText(e, tr('Enregistrement impossible.')),
            error: true);
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) return const SizedBox.shrink();
    final enabled = _enabled;
    return SettingsGroup(
      icon: AppIcons.moon,
      title: tr('Idées pour ce soir'),
      footer: tr('Chaque compte peut aussi les désactiver pour lui, et vous '
          'pouvez le faire à sa place dans Utilisateurs.'),
      children: [
        if (_error != null)
          SettingsEmptyNote(_error!, icon: Icons.cloud_off_rounded)
        else if (enabled == null)
          const SettingsLoading()
        else
          SettingsSwitchTile(
            title: tr('Proposer des idées pour ce soir'),
            subtitle: enabled
                ? tr('Des titres à regarder, sur l’accueil et parfois en '
                    'notification.')
                : tr('Personne n’en reçoit. Chaque compte retrouvera son '
                    'choix quand vous les réactiverez.'),
            value: enabled,
            onChanged: _saving ? null : _save,
          ),
      ],
    );
  }
}
