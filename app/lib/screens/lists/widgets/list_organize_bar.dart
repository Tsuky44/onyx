import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/app_platform.dart';
import '../../../utils/responsive.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';

/// Ce qui remplace les onglets et le tri pendant qu'on range la liste : la
/// consigne, « Nouvelle catégorie » et « Terminer ». Les onglets s'effacent
/// parce qu'on range tous les titres, dans l'ordre de la liste : un onglet ou
/// un tri en cacherait une partie, et l'ordre lâché ne serait pas celui qu'on
/// voit.
class ListOrganizeBar extends StatelessWidget {
  const ListOrganizeBar({
    super.key,
    required this.onNewSection,
    required this.onDone,
  });

  final VoidCallback onNewSection;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final hint = Text(
      AppPlatform.isMobile || AppPlatform.isTouchBrowser
          ? tr('Appui sur une affiche, puis glissez-la dans une catégorie : '
              'elle va à la fin, ou entre deux affiches si vous l’y posez.')
          : tr('Glissez une affiche dans une catégorie : elle va à la fin, '
              'ou entre deux affiches si vous l’y posez.'),
      style: const TextStyle(
          color: AppColors.textSecondary, fontSize: AppType.subhead),
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OnyxCapsuleButton(
          label: tr('Nouvelle catégorie'),
          icon: AppIcons.newSection,
          onPressed: onNewSection,
        ),
        OnyxCapsuleButton(
          label: tr('Terminer'),
          icon: AppIcons.check,
          primary: true,
          onPressed: onDone,
        ),
      ],
    );
    if (AppLayout.isCompact(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [hint, const SizedBox(height: 12), actions],
      );
    }
    return Row(
      children: [
        Expanded(child: hint),
        const SizedBox(width: 16),
        actions,
      ],
    );
  }
}
