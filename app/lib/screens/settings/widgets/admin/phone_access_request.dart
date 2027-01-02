import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../settings_ui.dart';

/// Une demande d'accès sur un téléphone : qui, puis deux boutons larges en
/// toutes lettres. Trois petites icônes côte à côte se confondaient au pouce,
/// et l'une d'elles crée un compte.
class PhoneAccessRequest extends StatelessWidget {
  const PhoneAccessRequest({
    super.key,
    required this.username,
    required this.details,
    required this.busy,
    required this.onDeny,
    required this.onApprove,
    required this.onChooseGrants,
  });

  final String username;
  final String details;
  final bool busy;
  final VoidCallback onDeny;
  final VoidCallback onApprove;

  /// Nul pour qui ne peut pas choisir les droits accordés.
  final VoidCallback? onChooseGrants;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              UserAvatar(username, size: 40, rounded: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      username,
                      style: const TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      details,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : onDeny,
                  child: Text(tr('Refuser')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : onApprove,
                  child: Text(tr('Accepter')),
                ),
              ),
            ],
          ),
          if (onChooseGrants != null)
            TextButton(
              onPressed: busy ? null : onChooseGrants,
              child: Text(tr('Accepter avec des droits précis')),
            )
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }
}
