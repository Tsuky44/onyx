import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../models/server_activity.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../tv/tv_mode.dart';
import '../user_admin_sections.dart' show promptPassword;
import '../widgets/device_tile.dart';
import '../widgets/account_cards.dart';
import '../widgets/account_profile_card.dart';
import '../widgets/other_devices_group.dart';
import '../widgets/otp_security_group.dart';
import '../widgets/settings_ui.dart';
import '../widgets/tonight_settings.dart';
import '../../../l10n/tr.dart';
import '../../../utils/password_policy.dart';
import '../../../widgets/global/onyx_dialog.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  List<ConnectedDevice>? _devices;
  String? _devicesError;
  int? _busyDevice;

  /// Les appareils montrés d'emblée ; « Afficher plus » déroule les autres.
  static const _devicesShown = 4;
  bool _showAllDevices = false;

  /// Celui-ci d'abord, puis les autres dans l'ordre du serveur : il ne doit
  /// pas disparaître sous « Afficher plus ».
  List<ConnectedDevice> _shownDevices(List<ConnectedDevice> devices) {
    final ordered = [
      ...devices.where((d) => d.isCurrent),
      ...devices.where((d) => !d.isCurrent),
    ];
    return _showAllDevices ? ordered : ordered.take(_devicesShown).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = context.read<ApiClient>();
    await Future.wait([
      api.getMyDevices().then((devices) {
        if (mounted) {
          setState(() {
            _devices = devices;
            _devicesError = null;
          });
        }
      }).catchError((Object e) {
        if (mounted) {
          setState(() => _devicesError =
              settingsErrorText(e, tr('Impossible de charger vos appareils.')));
        }
      }),
    ]);
  }

  Future<void> _changePassword() async {
    final current = await promptPassword(
      context,
      title: tr('Mot de passe actuel'),
      label: tr('Mot de passe actuel'),
    );
    if (current == null || !mounted) return;
    final next = await promptPassword(
      context,
      title: tr('Nouveau mot de passe'),
      minLength: minNewPasswordLength,
    );
    if (next == null || !mounted) return;
    try {
      await context.read<ApiClient>().changeOwnPassword(current, next);
      if (mounted) showSettingsSnack(context, tr('Mot de passe mis à jour.'));
    } catch (_) {
      if (mounted) {
        showSettingsSnack(context, tr('Mot de passe actuel incorrect.'),
            error: true);
      }
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Supprimer votre compte ?'),
      message:
          tr('Votre compte, votre progression, vos réglages et vos sessions '
              'sont effacés de ce serveur, définitivement. Les fichiers de '
              'la médiathèque ne sont pas touchés.'),
      confirmLabel: tr('Continuer'),
    );
    if (!confirmed || !mounted) return;
    final password = await promptPassword(
      context,
      title: tr('Confirmez avec votre mot de passe'),
      label: tr('Mot de passe'),
    );
    if (password == null || !mounted) return;
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    try {
      await context.read<ApiClient>().deleteOwnAccount(password);
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context,
            settingsErrorText(e, tr('Impossible de supprimer le compte.')),
            error: true);
      }
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    await auth.logout();
  }

  Future<void> _revoke(ConnectedDevice device) async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Déconnecter {0} ?', [device.displayName]),
      message: tr('Cet appareil devra se reconnecter pour accéder au serveur. '
          'Une lecture en cours s’arrêtera.'),
      confirmLabel: tr('Déconnecter'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busyDevice = device.id);
    try {
      await context.read<ApiClient>().revokeMyDevice(device.id);
      if (mounted) {
        showSettingsSnack(context, tr('{0} déconnecté.', [device.displayName]));
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Échec de la déconnexion.')),
            error: true);
      }
    }
    if (!mounted) return;
    setState(() => _busyDevice = null);
    _load();
  }

  Future<void> _revokeOthers() async {
    final others = (_devices ?? const []).where((d) => !d.isCurrent).toList();
    if (others.isEmpty) return;
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Déconnecter les autres appareils ?'),
      message: tr(
          '{0} appareil{1} devront se reconnecter. Celui-ci reste connecté.',
          [others.length, others.length > 1 ? 's' : '']),
      confirmLabel: tr('Tout déconnecter'),
    );
    if (!confirmed || !mounted) return;
    final api = context.read<ApiClient>();
    for (final device in others) {
      try {
        await api.revokeMyDevice(device.id);
      } catch (_) {
        // Un appareil qui échoue ne retient pas les autres ; la liste rechargée
        // dit ce qu'il reste.
      }
    }
    if (!mounted) return;
    showSettingsSnack(context, tr('Les autres appareils ont été déconnectés.'));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final devices = _devices;
    final others = devices?.where((d) => !d.isCurrent).length ?? 0;

    final p = auth.permissions;
    // Comme l'onglet : un téléviseur sans droit de partage n'a rien à y voir.
    final shares = p.shareMedia || !TvMode.isTv;

    final devicesGroup = SettingsGroup(
      icon: Icons.devices_rounded,
      title: tr('Mes appareils connectés'),
      subtitle: tr('Une session inutilisée pendant 90 jours est fermée '
          'automatiquement.'),
      children: [
        if (_devicesError != null)
          SettingsEmptyNote(_devicesError!, icon: Icons.error_outline)
        else if (devices == null)
          const SettingsLoading()
        else if (devices.isEmpty)
          SettingsEmptyNote(tr('Aucun appareil.'))
        else ...[
          for (final device in _shownDevices(devices))
            DeviceTile(
              device: device,
              busy: _busyDevice == device.id,
              onRevoke: device.isCurrent ? null : () => _revoke(device),
            ),
          if (devices.length > _devicesShown)
            SettingsTile(
              icon: _showAllDevices
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              title: _showAllDevices
                  ? tr('Afficher moins')
                  : tr('Afficher plus ({0})', [devices.length - _devicesShown]),
              showChevron: false,
              onTap: () => setState(() => _showAllDevices = !_showAllDevices),
            ),
          // En bas de la liste plutôt qu'en tête de carte : dans une colonne
          // étroite, le bouton ne laissait plus de place au titre.
          if (others > 0)
            SettingsTile(
              icon: Icons.logout_rounded,
              title: tr('Déconnecter les autres'),
              destructive: true,
              showChevron: false,
              onTap: _revokeOthers,
            ),
        ],
      ],
    );

    return SettingsPage(
      title: tr('Mon compte'),
      description: tr(
          'Votre profil sur {0}, ce qu’il peut faire et où il est connecté.',
          [auth.activeServer?.displayName ?? tr('ce serveur')]),
      // Seule, hors de l'écran des paramètres, la page garde sa colonne.
      maxWidth: SettingsPage.cardsMaxWidth,
      fill: true,
      inlineDescription: true,
      onRefresh: _load,
      children: [
        const AccountProfileCard(),
        // En colonnes, chaque carte à sa hauteur : les appareils, longs,
        // ne laissent plus un vide sous la sécurité ou la synchro (ADR
        // 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur).
        // Repliée en deux colonnes, la troisième passe sous la première : la
        // sécurité et la synchro, courtes, sous les appareils ; la colonne
        // des droits, longue, reste seule.
        SettingsCardColumns(
          minColumnWidth: SettingsPage.userColumnMinWidth,
          flex: const [5, 4, 4],
          columns: [
            [
              const AccountNoticesCard(),
              const AccountTonightCard(),
              devicesGroup,
              if (shares) const AccountSharesCard(),
            ],
            [
              const OtherDevicesGroup(),
              const AccountRightsGroup(),
              SettingsGroup(
                icon: Icons.logout_rounded,
                title: tr('Session'),
                children: [
                  SettingsTile(
                    title: tr('Se déconnecter'),
                    subtitle: tr('Fermer la session de cet appareil'),
                    destructive: true,
                    showChevron: false,
                    onTap: () async {
                      final navigator = Navigator.of(context);
                      if (!await confirmSignOut(context) || !mounted) return;
                      navigator.popUntil((route) => route.isFirst);
                      await auth.logout();
                    },
                  ),
                  SettingsTile(
                    title: tr('Supprimer mon compte'),
                    subtitle:
                        tr('Effacer ce compte et ses données de ce serveur'),
                    destructive: true,
                    showChevron: false,
                    onTap: _deleteAccount,
                  ),
                ],
              ),
            ],
            [
              OtpSecurityGroup(leading: [
                SettingsTile(
                  title: tr('Changer mon mot de passe'),
                  subtitle: tr('Vos autres appareils restent connectés.'),
                  onTap: _changePassword,
                ),
              ]),
              const AccountEmbyCard(),
            ],
          ],
        ),
      ],
    );
  }
}
