import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../services/tv_link_host.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/app_platform.dart';

/// Un formulaire de connexion, seul ou avec le QR du téléphone : côte à côte
/// quand la place y est, le QR sous le formulaire sinon (ADR-0020).
///
/// Partagé par l'écran de connexion et « Ajouter un utilisateur » : la même
/// personne retrouve le même geste aux deux endroits.
class PhoneSignInSplit extends StatelessWidget {
  const PhoneSignInSplit({
    super.key,
    required this.form,
    required this.panel,
    this.formWidth = 420,
  });

  final Widget form;

  /// Le QR. Null : le formulaire seul.
  final Widget? panel;

  /// La largeur que le formulaire ne dépasse pas.
  final double formWidth;

  /// La largeur d'écran à partir de laquelle le QR tient à côté du formulaire.
  static const double sideBySideWidth = 880;

  /// Le QR se propose là où un téléphone peut scanner l'écran. Pas sur un
  /// téléphone : c'est lui qui scanne. Pas non plus sur une télévision, qui a
  /// son propre écran de liaison, sauf celle de LG, dont la page ne peut pas
  /// le faire tourner (ADR-0076).
  static bool offeredOn(BuildContext context) {
    final tv = TvScope.of(context);
    if (tv && TvLinkHost.isSupported) return false;
    return tv ||
        AppPlatform.isDesktop ||
        MediaQuery.sizeOf(context).shortestSide >= 600;
  }

  @override
  Widget build(BuildContext context) {
    final panel = this.panel;
    final form = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: formWidth),
      child: this.form,
    );
    if (panel == null) return form;

    if (MediaQuery.sizeOf(context).width >= sideBySideWidth) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: form),
          const SizedBox(width: 48),
          Container(width: 1, height: 300, color: AppColors.glassBorder),
          const SizedBox(width: 48),
          SizedBox(width: 280, child: panel),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: formWidth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          this.form,
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(child: Divider(color: AppColors.glassBorder)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(tr('ou'),
                    style: const TextStyle(color: AppColors.textMuted)),
              ),
              Expanded(child: Divider(color: AppColors.glassBorder)),
            ],
          ),
          const SizedBox(height: 24),
          panel,
        ],
      ),
    );
  }
}
