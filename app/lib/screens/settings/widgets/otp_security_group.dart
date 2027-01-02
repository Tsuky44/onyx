import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../models/otp.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../widgets/global/otp_code_dialog.dart';
import '../user_admin_sections.dart' show promptPassword;
import 'settings_ui.dart';
import '../../../l10n/tr.dart';

/// Active la validation en deux étapes du compte connecté ; vrai quand c'est
/// fait. Le profil porte aussi l'état (la liste des comptes l'affiche) : il se
/// relit avec lui.
Future<bool> enableOwnOtp(BuildContext context) async {
  final api = context.read<ApiClient>();
  final auth = context.read<AuthProvider>();
  final OtpSetup setup;
  try {
    setup = await api.startOtpSetup();
  } catch (e) {
    if (context.mounted) {
      showSettingsSnack(
          context, settingsErrorText(e, tr('Activation impossible.')),
          error: true);
    }
    return false;
  }
  if (!context.mounted) return false;
  final codes = await showOtpCodeDialog<List<String>>(
    context,
    title: tr('Activer la validation en deux étapes'),
    setup: setup,
    verify: api.enableOtp,
    recoveryCodesOf: (codes) => codes,
  );
  if (codes == null) return false;
  auth.refreshProfile();
  if (context.mounted) {
    showSettingsSnack(context, tr('Validation en deux étapes activée.'));
  }
  return true;
}

/// La validation en deux étapes du compte connecté (ADR-0041) : l'activer, en
/// tirer de nouveaux codes de secours, la désactiver quand la politique du
/// serveur le permet.
class OtpSecurityGroup extends StatefulWidget {
  const OtpSecurityGroup({super.key});

  @override
  State<OtpSecurityGroup> createState() => _OtpSecurityGroupState();
}

class _OtpSecurityGroupState extends State<OtpSecurityGroup> {
  OtpStatus? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await context.read<ApiClient>().getOtpStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = settingsErrorText(
          e, tr('Impossible de lire l’état de la validation en deux étapes.')));
    }
  }

  Future<void> _enable() async {
    if (await enableOwnOtp(context) && mounted) _load();
  }

  Future<void> _regenerate() async {
    final password = await promptPassword(
      context,
      title: tr('Nouveaux codes de secours'),
      label: tr('Mot de passe'),
      hint: tr('Les anciens codes ne fonctionneront plus.'),
    );
    if (password == null || !mounted) return;
    try {
      final codes =
          await context.read<ApiClient>().regenerateOtpRecoveryCodes(password);
      if (!mounted) return;
      await showRecoveryCodesDialog(context, codes);
      _load();
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context, settingsErrorText(e, tr('Échec.')),
            error: true);
      }
    }
  }

  Future<void> _disable() async {
    final password = await promptPassword(
      context,
      title: tr('Désactiver la validation en deux étapes'),
      label: tr('Mot de passe'),
      hint: tr('Le mot de passe suffira de nouveau pour vous connecter.'),
    );
    if (password == null || !mounted) return;
    try {
      await context.read<ApiClient>().disableOtp(password);
      if (!mounted) return;
      showSettingsSnack(context, tr('Validation en deux étapes désactivée.'));
      _load();
      context.read<AuthProvider>().refreshProfile();
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Désactivation impossible.')),
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return SettingsGroup(
      icon: Icons.verified_user_outlined,
      title: tr('Validation en deux étapes'),
      footer: status != null && status.required
          ? tr('Obligatoire pour ce compte sur ce serveur.')
          : tr('Un code de votre téléphone s’ajoute au mot de passe à chaque '
              'connexion.'),
      children: [
        if (_error != null)
          SettingsEmptyNote(_error!, icon: Icons.error_outline)
        else if (status == null)
          const SettingsLoading()
        else if (status.policy == OtpPolicy.disabled) ...[
          SettingsTile(
            title: tr('Indisponible'),
            subtitle: tr('Un administrateur l’a désactivée sur ce serveur.'),
            showChevron: false,
          ),
          // Le code configuré reste en base et reviendrait avec la politique :
          // son titulaire peut le retirer d'ici.
          if (status.enabled)
            SettingsTile(
              title: tr('Supprimer mon code'),
              subtitle: tr('Sinon, il vous sera redemandé si la validation est '
                  'réactivée.'),
              destructive: true,
              showChevron: false,
              onTap: _disable,
            ),
        ] else if (!status.enabled)
          SettingsTile(
            title: tr('Activer'),
            subtitle: status.required
                ? tr('Elle vous sera demandée à la prochaine connexion si '
                    'vous ne l’activez pas maintenant.')
                : tr('Avec Google Authenticator, Aegis, 1Password…'),
            onTap: _enable,
          )
        else ...[
          SettingsTile(
            title: tr('Activée'),
            subtitle: trPlural(status.recoveryCodesLeft,
                '{0} code de secours restant', '{0} codes de secours restants'),
            showChevron: false,
          ),
          SettingsTile(
            title: tr('Nouveaux codes de secours'),
            subtitle: tr('Remplace les codes que vous avez notés.'),
            onTap: _regenerate,
          ),
          if (!status.required)
            SettingsTile(
              title: tr('Désactiver'),
              destructive: true,
              showChevron: false,
              onTap: _disable,
            ),
        ],
      ],
    );
  }
}
