import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/password_reset.dart';
import '../../../../models/user.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_type.dart';
import '../../../../widgets/global/onyx_dialog.dart';
import '../admin_prompts.dart';
import '../settings_ui.dart';

/// Ce que l'administrateur a fait du dialogue.
enum PasswordResetChoice {
  /// Il préfère taper lui-même le nouveau mot de passe.
  typeIt,

  /// Le lien est dans le presse-papiers.
  linkCopied,
}

/// Envoie à [user] de quoi choisir un nouveau mot de passe : une notification
/// aux téléphones cochés, et toujours un lien (ADR
/// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe).
Future<PasswordResetChoice?> showPasswordResetDialog(
  BuildContext context, {
  required ApiClient api,
  required User user,
}) =>
    showOnyxDialog<PasswordResetChoice>(
      context: context,
      builder: (_) => _PasswordResetDialog(api: api, user: user),
    );

class _PasswordResetDialog extends StatefulWidget {
  const _PasswordResetDialog({required this.api, required this.user});

  final ApiClient api;
  final User user;

  @override
  State<_PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<_PasswordResetDialog> {
  /// Null tant que le serveur n'a pas répondu.
  List<ResetPhone>? _phones;
  Set<String> _chosen = {};
  PasswordResetTicket? _ticket;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final phones = await widget.api.getPasswordResetPhones(widget.user.id);
      if (!mounted) return;
      setState(() {
        _phones = phones;
        _chosen = {for (final phone in phones) phone.id};
      });
    } on Object catch (error) {
      if (!mounted) return;
      // Le lien reste possible sans la liste.
      setState(() {
        _phones = const [];
        _error = adminErrorText(error);
      });
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final ticket =
          await widget.api.createPasswordReset(widget.user.id, _chosen);
      if (mounted) setState(() => _ticket = ticket);
    } on Object catch (error) {
      if (mounted) setState(() => _error = adminErrorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ticket = _ticket;
    return ticket == null ? _ask() : _done(ticket);
  }

  Widget _ask() {
    final phones = _phones;
    final name = widget.user.username;
    return OnyxDialog(
      title: tr('Réinitialiser le mot de passe de {0}', [name]),
      icon: AppIcons.password,
      message: phones != null && phones.isEmpty
          ? tr('Aucun téléphone à prévenir pour ce compte. Créez un lien et '
              'envoyez-le à {0} par message.', [name])
          : tr('Une notification permettra à {0} de choisir son mot de passe, '
              'même sur un téléphone déconnecté. Décochez un appareil que '
              'd’autres utilisent.',
              [name]),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (phones == null)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            for (final phone in phones) _phoneTile(phone),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!,
                  style: const TextStyle(
                      color: AppColors.error, fontSize: AppType.footnote)),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _sending
                  ? null
                  : () =>
                      Navigator.of(context).pop(PasswordResetChoice.typeIt),
              child: Text(tr('Choisir le mot de passe moi-même')),
            ),
          ),
        ],
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
          label: _chosen.isEmpty ? tr('Créer un lien') : tr('Envoyer'),
          primary: true,
          onPressed: phones == null || _sending ? null : _send,
        ),
      ],
    );
  }

  Widget _phoneTile(ResetPhone phone) {
    final signedOutAt = phone.signedOutAt;
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: _chosen.contains(phone.id),
      onChanged: _sending
          ? null
          : (on) => setState(() => _chosen =
              on! ? {..._chosen, phone.id} : ({..._chosen}..remove(phone.id))),
      title: Text(
        [phone.name, phone.client, tr('Téléphone')]
            .firstWhere((label) => label.isNotEmpty),
        style: const TextStyle(
            color: AppColors.textPrimary, fontSize: AppType.subhead),
      ),
      subtitle: Text(
        signedOutAt == null
            ? tr('Connecté')
            : tr('Déconnecté le {0}', [formatDay(signedOutAt)]),
        style: const TextStyle(
            color: AppColors.textSecondary, fontSize: AppType.footnote),
      ),
    );
  }

  Widget _done(PasswordResetTicket ticket) {
    final link = widget.api.passwordResetLink(ticket);
    return OnyxDialog(
      title: ticket.sent == 0 ? tr('Lien créé') : tr('Notification envoyée'),
      icon: AppIcons.link,
      message: ticket.sent == 0
          ? tr('Envoyez-le à {0} par message.', [widget.user.username])
          : tr('Si rien n’arrive sur son téléphone, envoyez ce lien à {0}.',
              [widget.user.username]),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(link,
              style: const TextStyle(fontSize: AppType.footnote)),
          const SizedBox(height: 16),
          // L'adresse d'ici ne se joint pas toujours de dehors : le code vaut
          // avec celle que la personne utilise.
          Text(tr('Code (à saisir dans l’app) :')),
          const SizedBox(height: 4),
          SelectableText(ticket.token,
              style: const TextStyle(fontSize: AppType.footnote)),
          const SizedBox(height: 16),
          Text(
            tr('Valable 30 minutes, utilisable une seule fois.'),
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.footnote),
          ),
        ],
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Fermer'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
          label: tr('Copier le lien'),
          primary: true,
          onPressed: () {
            Clipboard.setData(ClipboardData(text: link));
            Navigator.of(context).pop(PasswordResetChoice.linkCopied);
          },
        ),
      ],
    );
  }
}
