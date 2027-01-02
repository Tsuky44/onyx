import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../widgets/global/onyx_dialog.dart';
import 'widgets/admin_prompts.dart';
import 'widgets/settings_ui.dart';

/// Crée une invitation et montre son lien. Faux si le serveur a refusé, ce qui
/// a déjà été dit à l'écran.
Future<bool> createInvitationLink(BuildContext context) async {
  try {
    final invitation = await context.read<ApiClient>().createInvitation();
    if (context.mounted) showInvitationLink(context, invitation);
    return true;
  } catch (e) {
    if (context.mounted) {
      showSettingsSnack(context, adminErrorText(e), error: true);
    }
    return false;
  }
}

/// Shows the link and the raw code together. The link is built from the
/// address this client uses, which may be LAN-only; the code always works,
/// and on the native apps it is the only way in.
void showInvitationLink(BuildContext context, Invitation invitation) {
  final link = context.read<ApiClient>().invitationLink(invitation);

  void copy(BuildContext dialog, String text, String done) {
    Clipboard.setData(ClipboardData(text: text));
    Navigator.of(dialog).pop();
    if (context.mounted) showSettingsSnack(context, done);
  }

  showOnyxDialog<void>(
    context: context,
    builder: (ctx) => OnyxDialog(
      title: tr('Invitation créée'),
      icon: AppIcons.link,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Lien (navigateur, même réseau que cette adresse) :')),
          const SizedBox(height: 4),
          SelectableText(link,
              style: const TextStyle(fontSize: AppType.footnote)),
          const SizedBox(height: 16),
          Text(tr('Code (à saisir dans l’app) :')),
          const SizedBox(height: 4),
          SelectableText(invitation.token,
              style: const TextStyle(fontSize: AppType.footnote)),
          const SizedBox(height: 16),
          Text(
            tr('Valable 7 jours, utilisable une seule fois.'),
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.footnote),
          ),
        ],
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Copier le code'),
          onPressed: () => copy(ctx, invitation.token, tr('Code copié.')),
        ),
        OnyxDialogAction(
          label: tr('Copier le lien'),
          primary: true,
          onPressed: () => copy(ctx, link, tr('Lien copié.')),
        ),
      ],
    ),
  );
}

/// Le « + » de la barre de titre d'un téléphone : inviter quelqu'un sans passer
/// par l'onglet Accès.
class GenerateInvitationButton extends StatefulWidget {
  const GenerateInvitationButton({super.key});

  @override
  State<GenerateInvitationButton> createState() =>
      _GenerateInvitationButtonState();
}

class _GenerateInvitationButtonState extends State<GenerateInvitationButton> {
  bool _creating = false;

  Future<void> _create() async {
    setState(() => _creating = true);
    await createInvitationLink(context);
    if (mounted) setState(() => _creating = false);
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tr('Générer une invitation'),
        icon: const Icon(AppIcons.add),
        onPressed: _creating ? null : _create,
      );
}
