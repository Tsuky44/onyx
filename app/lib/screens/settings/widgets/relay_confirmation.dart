import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_account.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../widgets/global/share_media_dialog.dart'
    show isLocalOnlyAddress;

/// L'accord demandé avant de confier une session au passage.
///
/// Par le réseau local, l'écran est forcément dans la maison. À distance, un QR
/// reçu par message suffirait à ouvrir le compte chez un inconnu : la personne
/// doit savoir ce qu'elle autorise.
class RelayConfirmation extends StatefulWidget {
  const RelayConfirmation({
    super.key,
    required this.deviceName,
    required this.serverUrl,
    required this.onConfirm,
    required this.onCancel,
  });

  final String? deviceName;

  /// L'adresse que ce téléphone utilise.
  final String serverUrl;

  /// Reçoit l'adresse à donner à l'écran.
  final ValueChanged<String> onConfirm;
  final VoidCallback onCancel;

  @override
  State<RelayConfirmation> createState() => _RelayConfirmationState();
}

class _RelayConfirmationState extends State<RelayConfirmation> {
  late final TextEditingController _address =
      TextEditingController(text: widget.serverUrl);

  /// Une adresse de la maison ne mène nulle part ailleurs. L'écran est
  /// peut-être quand même à côté (un téléviseur Samsung) : on propose, sans
  /// obliger.
  late final bool _localOnly =
      isLocalOnlyAddress(Uri.tryParse(widget.serverUrl));

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _confirm() {
    final typed = ServerAccount.normalizeUrl(_address.text);
    widget.onConfirm(typed.isEmpty ? widget.serverUrl : typed);
  }

  @override
  Widget build(BuildContext context) {
    const secondary = TextStyle(color: AppColors.textSecondary, height: 1.45);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.devices_rounded,
                  size: 56, color: AppColors.textSecondary),
              const SizedBox(height: 24),
              Text(
                tr('Connecter {0} ?',
                    [widget.deviceName ?? tr('cet appareil')]),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(
                tr('Il aura accès à votre compte. N’acceptez que si ce code '
                    's’affiche en ce moment sur un appareil devant vous, jamais '
                    's’il vous a été envoyé.'),
                textAlign: TextAlign.center,
                style: secondary,
              ),
              if (_localOnly) ...[
                const SizedBox(height: 24),
                TvDeferredKeyboard(
                  builder: (context, focusNode, canRequestFocus) => TextField(
                    focusNode: focusNode,
                    canRequestFocus: canRequestFocus,
                    controller: _address,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: tr('Adresse du serveur'),
                      prefixIcon: const Icon(Icons.dns_rounded),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Cette adresse ne marche que chez vous. Si l’appareil est '
                      'ailleurs, indiquez l’adresse publique du serveur.'),
                  style: secondary,
                ),
              ],
              const SizedBox(height: 28),
              FilledButton(
                onPressed: _confirm,
                child: Text(tr('Connecter')),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: widget.onCancel,
                child: Text(tr('Annuler')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
