import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/password_reset.dart';
import '../../theme/app_icons.dart';
import '../../tv/tv_deferred_keyboard.dart';
import '../../widgets/global/onyx_dialog.dart';
import 'new_password_screen.dart';

/// Demande le lien envoyé par l'administrateur et ouvre l'écran du nouveau mot
/// de passe. [serverUrl] : l'adresse déjà saisie, pour qui n'a que le code.
Future<void> openResetLink(BuildContext context, String serverUrl) async {
  final link = await showOnyxDialog<PasswordResetLink>(
    context: context,
    builder: (_) => _ResetLinkDialog(serverUrl: serverUrl),
  );
  if (link == null || !context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => NewPasswordScreen(link: link),
  ));
}

class _ResetLinkDialog extends StatefulWidget {
  const _ResetLinkDialog({required this.serverUrl});

  final String serverUrl;

  @override
  State<_ResetLinkDialog> createState() => _ResetLinkDialogState();
}

class _ResetLinkDialogState extends State<_ResetLinkDialog> {
  final _link = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _open() {
    final link = PasswordResetLink.tryParse(_link.text,
        fallbackServer: widget.serverUrl);
    if (link == null) {
      setState(() =>
          _error = tr('Collez le lien ou le code, tel que vous l’avez reçu.'));
      return;
    }
    Navigator.of(context).pop(link);
  }

  @override
  Widget build(BuildContext context) {
    return OnyxDialog(
      title: tr('Mot de passe oublié'),
      icon: AppIcons.password,
      message: tr('Demandez à l’administrateur du serveur de réinitialiser '
          'votre mot de passe. Vous recevrez une notification, ou un lien à '
          'coller ici.'),
      content: TvDeferredKeyboard(
        builder: (context, focusNode, canRequestFocus) => TextField(
          controller: _link,
          focusNode: focusNode,
          canRequestFocus: canRequestFocus,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: tr('Lien ou code'),
            errorText: _error,
            errorMaxLines: 3,
          ),
          onSubmitted: (_) => _open(),
        ),
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
            label: tr('Continuer'), primary: true, onPressed: _open),
      ],
    );
  }
}
