import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/focus_fill.dart';

/// Les interrupteurs des paramètres : allumés en blanc, comme le bouton
/// principal de l'app (PROJECT_DESIGN §8), éteints en gris. Le bleu du
/// Material par défaut faisait de l'accent une couleur de remplissage.
abstract final class SettingsSwitchTheme {
  static final SwitchThemeData standard = SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected)
            ? AppColors.background
            : AppColors.textSecondary),
    trackColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected)
            ? AppColors.textPrimary
            : Colors.white.withValues(alpha: 0.14)),
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  );

  /// Sur la ligne remplie de blanc par la télécommande : la piste allumée
  /// passe à l'encre, le rond au blanc.
  static final SwitchThemeData onFocusFill = SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected)
            ? FocusFill.fill
            : FocusFill.ink.withValues(alpha: 0.6)),
    trackColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected)
            ? FocusFill.ink
            : FocusFill.ink.withValues(alpha: 0.18)),
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  );
}
