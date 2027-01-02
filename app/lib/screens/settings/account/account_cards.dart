import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/otp.dart';
import '../../../providers/auth_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../services/api_client.dart';
import '../pages/my_notifications_page.dart';
import '../pages/shares_page.dart';
import '../widgets/media_thumb.dart';
import '../widgets/settings_ui.dart';
import '../widgets/tonight_settings.dart';
import 'account_actions.dart';
import 'account_controller.dart';
import 'account_parts.dart';
import 'account_rights.dart';

/// Les cartes courtes de « Mon compte ». Chacune résume une page plus longue et
/// y mène ; l'état qu'elles montrent vient d'[AccountController].

/// Vrai quand le compte peut activer la validation en deux étapes et ne l'a pas
/// fait.
bool _canEnableOtp(OtpStatus? otp) =>
    otp != null && !otp.enabled && otp.policy != OtpPolicy.disabled;

/// Ce qui mérite un geste : la validation en deux étapes et les appareils
/// oubliés.
class AccountTodoCard extends StatelessWidget {
  const AccountTodoCard({super.key, required this.controller});
  final AccountController controller;

  @override
  Widget build(BuildContext context) {
    final otp = controller.otp.value;
    final idle = controller.idle;
    final waiting = (otp == null && controller.otp.error == null) ||
        (controller.devices.value == null && controller.devices.error == null);
    final todo = [
      if (_canEnableOtp(otp))
        _TodoRow(
          icon: AppIcons.shield,
          title: tr('Validation en deux étapes'),
          subtitle: tr('Un code en plus du mot de passe'),
          action: tr('Activer'),
          onPressed: () => activateOtp(context, controller),
        ),
      if (idle.isNotEmpty)
        _TodoRow(
          icon: Icons.schedule_rounded,
          title: trPlural(
              idle.length, '{0} appareil inactif', '{0} appareils inactifs'),
          subtitle: tr('Pas vus depuis 30 jours'),
          action: tr('Choisir'),
          onPressed: () => controller.selectEverywhere(idle),
        ),
    ];
    return AccountCard(
      title: tr('À vérifier'),
      children: [
        if (todo.isNotEmpty)
          ...todo
        else if (waiting)
          const AccountWaiting()
        else
          AccountNote(
            tr('Rien à signaler sur votre compte.'),
            icon: Icons.check_circle_rounded,
            color: AppColors.success,
          ),
      ],
    );
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
        child: Row(children: [
          Icon(icon, size: 20, color: AppColors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: AppType.subhead,
                        fontWeight: FontWeight.w600)),
                Text(subtitle,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AccountButton(label: action, onPressed: onPressed),
        ]),
      );
}

/// Le mot de passe et la validation en deux étapes.
class AccountSecurityCard extends StatelessWidget {
  const AccountSecurityCard({super.key, required this.controller});
  final AccountController controller;

  @override
  Widget build(BuildContext context) => AccountCard(
        icon: Icons.lock_outline_rounded,
        title: tr('Sécurité'),
        children: [
          SettingsTile(
            dense: true,
            title: tr('Changer mon mot de passe'),
            subtitle: tr('Vos autres appareils restent connectés.'),
            onTap: () => changeOwnPassword(context),
          ),
          AccountOtpTile(controller: controller),
        ],
      );
}

class AccountOtpTile extends StatelessWidget {
  const AccountOtpTile({super.key, required this.controller});
  final AccountController controller;

  @override
  Widget build(BuildContext context) {
    final otp = controller.otp.value;
    if (otp == null) {
      final error = controller.otp.error;
      return error == null
          ? const AccountWaiting()
          : AccountNote(error, icon: Icons.error_outline);
    }
    if (_canEnableOtp(otp)) {
      return SettingsTile(
        dense: true,
        title: tr('Activer la validation en deux étapes'),
        subtitle: otp.required
            ? tr('La validation en deux étapes est obligatoire pour ce '
                'compte sur ce serveur.')
            : tr('Avec Google Authenticator, Aegis, 1Password…'),
        onTap: () => activateOtp(context, controller),
      );
    }
    final unavailable = otp.policy == OtpPolicy.disabled;
    return SettingsTile(
      dense: true,
      title: unavailable
          ? tr('Validation en deux étapes')
          : tr('Validation en deux étapes activée'),
      subtitle: unavailable
          ? tr('Un administrateur l’a désactivée sur ce serveur.')
          : trPlural(otp.recoveryCodesLeft, '{0} code de secours restant',
              '{0} codes de secours restants'),
      onTap: () => manageOtp(context, controller),
    );
  }
}

/// La synchro Emby : son état, « Synchroniser », et la page pour lier ou
/// délier.
class AccountEmbyCard extends StatelessWidget {
  const AccountEmbyCard({super.key, required this.controller});
  final AccountController controller;

  @override
  Widget build(BuildContext context) {
    final status = controller.emby.value;
    final error = controller.emby.error;
    void manage() => manageEmby(context, controller);
    final failed = status?.lastError.isNotEmpty ?? false;
    return AccountCard(
      icon: Icons.sync_rounded,
      title: tr('Synchro Emby'),
      trailing: status == null || !status.linked
          ? null
          : failed
              ? SettingsPill(tr('Erreur'), color: AppColors.error)
              : status.lastSyncAt != null
                  ? SettingsPill(tr('À jour'), color: AppColors.success)
                  : null,
      children: [
        if (status == null)
          error == null
              ? const AccountWaiting()
              : AccountNote(error, icon: Icons.error_outline)
        else if (!status.linked)
          SettingsTile(
            dense: true,
            title: tr('Lier un compte Emby'),
            subtitle: tr('Reprendre ici ce que vous regardiez sur Emby'),
            onTap: manage,
          )
        else ...[
          SettingsTile(
            dense: true,
            title: tr('Synchroniser maintenant'),
            subtitle: embySummary(status),
            compactTrailing: true,
            trailing: controller.isSyncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded,
                    size: 19, color: AppColors.textSecondary),
            onTap: controller.isSyncing
                ? null
                : () => syncEmby(context, controller),
          ),
          SettingsTile(
            dense: true,
            title: tr('Gérer la liaison'),
            subtitle: status.url,
            onTap: manage,
          ),
        ],
      ],
    );
  }
}

/// Où en est la synchro, ou ce qui l'a arrêtée.
String embySummary(EmbyLinkStatus status) {
  if (status.lastError.isNotEmpty) return status.lastError;
  final last = status.lastSyncAt;
  return last == null
      ? tr('Pas encore synchronisée')
      : tr('Synchronisée le {0}', [LocaleFormats.weekdayDate(last)]);
}

class AccountNoticesCard extends StatelessWidget {
  const AccountNoticesCard({super.key});

  @override
  Widget build(BuildContext context) => AccountCard(
        icon: AppIcons.bell,
        title: tr('Notifications'),
        children: [
          SettingsTile(
            dense: true,
            title: tr('Mes notifications'),
            subtitle: tr('Vos appareils, le silence la nuit'),
            onTap: () => openMyNotifications(context),
          ),
          if (AccountTonightTile.isShown(context)) const AccountTonightTile(),
        ],
      );
}

/// Les liens actifs du compte, deux au plus, qu'on coupe d'ici ; la page
/// entière les montre tous.
class AccountSharesCard extends StatelessWidget {
  const AccountSharesCard({super.key, required this.controller});
  final AccountController controller;

  static const _shown = 2;

  @override
  Widget build(BuildContext context) {
    final active = controller.activeShares;
    final error = controller.shares.error;
    void open() => manageShares(context, controller);
    return AccountCard(
      icon: Icons.link_rounded,
      title: tr('Liens de partage'),
      trailing: active.isEmpty ? null : SettingsPill('${active.length}'),
      children: [
        if (!controller.canShare)
          SettingsTile(
            dense: true,
            title: tr('Ouvrir un lien reçu'),
            subtitle: tr('Collez le lien qu’on vous a envoyé'),
            onTap: open,
          )
        else ...[
          if (controller.shares.value == null)
            error == null
                ? const AccountWaiting()
                : AccountNote(error, icon: Icons.error_outline)
          else if (active.isEmpty)
            AccountNote(
                tr('Aucun lien actif. Partagez un titre depuis sa fiche.')),
          for (final share in active.take(_shown))
            SettingsTile(
              dense: true,
              leading: MediaThumb(
                posterUrl: share.posterUrl ?? '',
                width: 26,
                isShow: share.mediaType != 'movie',
              ),
              title: share.subtitle.isEmpty
                  ? share.title
                  : tr('{0} · {1}', [share.title, share.subtitle]),
              subtitle: mediaShareSummary(share),
              compactTrailing: true,
              trailing: IconButton(
                tooltip: tr('Couper le lien'),
                onPressed: () => cutShare(context, controller, share),
                icon: const Icon(Icons.link_off_rounded, size: 19),
              ),
              onTap: open,
            ),
          SettingsTile(
            dense: true,
            title: active.length > _shown
                ? tr('Voir les {0} liens', [active.length])
                : tr('Gérer mes liens'),
            subtitle: tr('Liens terminés, ouvrir un lien reçu'),
            onTap: open,
          ),
        ],
      ],
    );
  }
}

class AccountSessionCard extends StatelessWidget {
  const AccountSessionCard({super.key});

  @override
  Widget build(BuildContext context) => AccountCard(
        icon: Icons.logout_rounded,
        title: tr('Session'),
        children: const [AccountSignOutTile(), AccountDeleteTile()],
      );
}

class AccountSignOutTile extends StatelessWidget {
  const AccountSignOutTile({super.key});

  @override
  Widget build(BuildContext context) => SettingsTile(
        dense: true,
        title: tr('Se déconnecter'),
        subtitle: tr('Fermer la session de cet appareil'),
        destructive: true,
        showChevron: false,
        onTap: () => signOut(context),
      );
}

class AccountDeleteTile extends StatelessWidget {
  const AccountDeleteTile({super.key});

  @override
  Widget build(BuildContext context) => SettingsTile(
        dense: true,
        title: tr('Supprimer mon compte'),
        subtitle: tr('Effacer ce compte et ses données de ce serveur'),
        destructive: true,
        showChevron: false,
        onTap: () => deleteOwnAccount(context),
      );
}

/// Les mêmes entrées en une seule colonne : à la télécommande, on descend une
/// liste plutôt que de sauter d'une petite carte à l'autre.
class AccountTvMenu extends StatelessWidget {
  const AccountTvMenu({super.key, required this.controller});
  final AccountController controller;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final emby = controller.emby.value;
    final active = controller.activeShares.length;
    return SettingsCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          SettingsTile(
            dense: true,
            title: tr('Changer mon mot de passe'),
            subtitle: tr('Vos autres appareils restent connectés.'),
            onTap: () => changeOwnPassword(context),
          ),
          AccountOtpTile(controller: controller),
          SettingsTile(
            dense: true,
            title: tr('Mes notifications'),
            subtitle: tr('Vos appareils, le silence la nuit'),
            onTap: () => openMyNotifications(context),
          ),
          if (AccountTonightTile.isShown(context)) const AccountTonightTile(),
          SettingsTile(
            dense: true,
            title: tr('Synchro Emby'),
            subtitle: emby == null
                ? controller.emby.error
                : emby.linked
                    ? embySummary(emby)
                    : tr('Reprendre ici ce que vous regardiez sur Emby'),
            onTap: () => manageEmby(context, controller),
          ),
          // Sans droit de partage, un téléviseur n'a rien à y voir : on n'y
          // colle pas un lien reçu.
          if (controller.canShare)
            SettingsTile(
              dense: true,
              title: tr('Liens de partage'),
              subtitle: active == 0
                  ? tr('Aucun lien actif')
                  : trPlural(active, '{0} lien actif', '{0} liens actifs'),
              onTap: () => manageShares(context, controller),
            ),
          SettingsTile(
            dense: true,
            title: tr('Mes droits'),
            subtitle: rightsSummary(auth),
            onTap: () => showRights(context),
          ),
          const AccountSignOutTile(),
          const AccountDeleteTile(),
        ],
      ),
    );
  }
}
