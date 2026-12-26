import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/media_share.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../pages/emby_sync_page.dart';
import '../pages/my_notifications_page.dart';
import '../pages/shares_page.dart';
import 'media_thumb.dart';
import 'settings_ui.dart';
import 'user_rights.dart';

/// Les cartes de « Mon compte » qui résument une page plus longue : les
/// droits du compte, la synchro Emby et les liens de partage. Les deux
/// dernières ouvrent leur page entière en sous-page — lier ou délier Emby,
/// ouvrir un lien reçu, revoir les liens terminés —, et se relisent au
/// retour.

Future<void> _openEmby(BuildContext context) => pushSettingsSubpage(context,
    title: tr('Synchro Emby'), builder: (_) => const EmbySyncPage());

Future<void> _openShares(BuildContext context) => pushSettingsSubpage(context,
    title: tr('Liens de partage'), builder: (_) => const SharesPage());

/// L'entrée de « Mes notifications ». Les groupes, eux, sont dans
/// l'administration.
class AccountNoticesCard extends StatelessWidget {
  const AccountNoticesCard({super.key});

  @override
  Widget build(BuildContext context) => SettingsGroup(
        children: [
          SettingsTile(
            icon: AppIcons.bell,
            title: tr('Mes notifications'),
            subtitle: tr('Vos appareils, le silence la nuit'),
            onTap: () => openMyNotifications(context),
          ),
        ],
      );
}

/// Ce que le compte a le droit de faire sur ce serveur, lu dans ses
/// permissions : un membre sait à qui demander, sans fouiller l'administration.
class AccountRightsGroup extends StatelessWidget {
  const AccountRightsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final p = auth.permissions;
    final server = auth.activeServer?.displayName ?? tr('ce serveur');
    return SettingsGroup(
      icon: Icons.verified_user_outlined,
      title: tr('Ce que je peux faire'),
      subtitle: auth.isOwner
          ? tr('Tous les droits sur {0}', [server])
          : auth.currentUser?.isChild ?? false
              ? accountSummary(auth.currentUser!)
              : permissionsSummary(p),
      footer: auth.isOwner
          ? tr('Vous avez créé {0} : ces droits ne se retirent pas.', [server])
          : tr('Un administrateur de {0} peut changer vos droits.', [server]),
      children: [
        for (final (key, label) in permissionLabels)
          _RightRow(label: tr(label), granted: readPermission(p, key)),
      ],
    );
  }
}

class _RightRow extends StatelessWidget {
  const _RightRow({required this.label, required this.granted});
  final String label;
  final bool granted;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: granted
          ? tr('{0} : autorisé', [label])
          : tr('{0} : non autorisé', [label]),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(
              granted ? Icons.check_rounded : Icons.remove_rounded,
              size: 18,
              color: granted ? AppColors.textPrimary : AppColors.textMuted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color:
                      granted ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La synchro Emby en une carte : son état, « Synchroniser », et la page
/// complète pour lier ou délier.
class AccountEmbyCard extends StatefulWidget {
  const AccountEmbyCard({super.key});

  @override
  State<AccountEmbyCard> createState() => _AccountEmbyCardState();
}

class _AccountEmbyCardState extends State<AccountEmbyCard> {
  EmbyLinkStatus? _status;
  String? _error;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await context.read<ApiClient>().getEmbyLink();
      if (mounted) {
        setState(() {
          _status = status;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            settingsErrorText(e, tr('Impossible de lire la synchro Emby.')));
      }
    }
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    try {
      final result = await context.read<ApiClient>().syncEmbyNow();
      if (mounted) {
        showSettingsSnack(
            context,
            result.pulled == 0 && result.pushed == 0
                ? tr('Déjà à jour.')
                : tr('{0} reçue(s) d’Emby, {1} envoyée(s) à Emby.',
                    [result.pulled, result.pushed]));
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Échec de la synchronisation.')),
            error: true);
      }
    }
    if (!mounted) return;
    setState(() => _syncing = false);
    await _load();
  }

  Future<void> _manage() async {
    await _openEmby(context);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final lastSync = status?.lastSyncAt;
    return SettingsGroup(
      icon: Icons.sync_rounded,
      title: tr('Synchro Emby'),
      subtitle: tr('Votre progression, dans les deux sens'),
      children: [
        if (_error != null)
          SettingsEmptyNote(_error!, icon: Icons.error_outline)
        else if (status == null)
          const SettingsLoading()
        else if (!status.linked)
          SettingsTile(
            title: tr('Lier un compte Emby'),
            subtitle: tr('Reprendre ici ce que vous regardiez sur Emby'),
            onTap: _manage,
          )
        else ...[
          SettingsTile(
            title: status.url,
            subtitle: status.lastError.isNotEmpty
                ? status.lastError
                : lastSync == null
                    ? tr('Pas encore synchronisée')
                    : tr('Synchronisée le {0}',
                        [LocaleFormats.weekdayDate(lastSync)]),
            showChevron: false,
          ),
          SettingsTile(
            title: tr('Synchroniser maintenant'),
            trailing: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onTap: _syncing ? null : _sync,
          ),
          SettingsTile(
            title: tr('Gérer la liaison'),
            onTap: _manage,
          ),
        ],
      ],
    );
  }
}

/// Les liens actifs du compte, trois au plus, qu'on coupe d'ici ; la page
/// entière les montre tous.
class AccountSharesCard extends StatefulWidget {
  const AccountSharesCard({super.key});

  static const _shown = 3;

  @override
  State<AccountSharesCard> createState() => _AccountSharesCardState();
}

class _AccountSharesCardState extends State<AccountSharesCard> {
  List<MediaShare>? _shares;
  String? _error;

  /// Le lien qu'on est en train de couper.
  int? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Sans le droit de partager, le compte n'a pas de liens : il n'en reçoit
  /// que des autres (ADR-0037 §11).
  bool get _canShare => context.read<AuthProvider>().permissions.shareMedia;

  Future<void> _load() async {
    if (!_canShare) return;
    try {
      final shares = await context.read<ApiClient>().listMediaShares();
      if (mounted) {
        setState(() {
          _shares = shares;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            settingsErrorText(e, tr('Impossible de charger vos liens.')));
      }
    }
  }

  Future<void> _open() async {
    await _openShares(context);
    if (mounted) await _load();
  }

  Future<void> _cut(MediaShare share) async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Couper ce lien ?'),
      message: tr(
          'Le lien vers « {0} » ne s’ouvrira plus, et une lecture en '
          'cours s’arrêtera tout de suite.',
          [share.title]),
      confirmLabel: tr('Couper'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = share.id);
    try {
      await context.read<ApiClient>().deleteMediaShare(share.id);
      if (mounted) showSettingsSnack(context, tr('Lien coupé.'));
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Échec de la suppression.')),
            error: true);
      }
    }
    if (!mounted) return;
    setState(() => _busy = null);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final shares = _shares;
    final active = shares?.where((s) => s.isActive).toList() ?? const [];
    return SettingsGroup(
      icon: Icons.link_rounded,
      title: tr('Mes liens de partage'),
      subtitle: tr('Se regardent sans compte, en invité'),
      children: [
        if (!context.watch<AuthProvider>().permissions.shareMedia)
          SettingsTile(
            title: tr('Ouvrir un lien reçu'),
            subtitle: tr('Collez le lien qu’on vous a envoyé'),
            onTap: _open,
          )
        else if (_error != null)
          SettingsEmptyNote(_error!, icon: Icons.error_outline)
        else if (shares == null)
          const SettingsLoading()
        else if (active.isEmpty)
          SettingsEmptyNote(
            tr('Aucun lien actif. Partagez un titre depuis sa fiche.'),
            icon: Icons.link_off_rounded,
          )
        else
          for (final share in active.take(AccountSharesCard._shown))
            SettingsTile(
              leading: MediaThumb(
                posterUrl: share.posterUrl ?? '',
                width: 32,
                isShow: share.mediaType != 'movie',
              ),
              title: share.subtitle.isEmpty
                  ? share.title
                  : tr('{0} · {1}', [share.title, share.subtitle]),
              subtitle: mediaShareSummary(share),
              trailing: _busy == share.id
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : IconButton(
                      tooltip: tr('Couper le lien'),
                      onPressed: () => _cut(share),
                      icon: const Icon(Icons.link_off_rounded),
                    ),
              onTap: _open,
            ),
        if (shares != null)
          SettingsTile(
            title: active.length > AccountSharesCard._shown
                ? tr('Voir les {0} liens', [active.length])
                : tr('Gérer mes liens'),
            subtitle: tr('Liens terminés, ouvrir un lien reçu'),
            onTap: _open,
          ),
      ],
    );
  }
}
