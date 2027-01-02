import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/app_type.dart';
import '../../../theme/focus_fill.dart';
import '../../../tv/tv_focus.dart';
import '../widgets/settings_ui.dart';

/// Les pièces communes aux cartes de « Mon compte ».

enum AccountButtonTone { soft, softDanger, danger }

/// Un bouton de carte, gris ou rouge. Le thème peint aussi en blanc un
/// `FilledButton.tonal` : deux boutons blancs côte à côte se valent.
class AccountButton extends StatelessWidget {
  const AccountButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = AccountButtonTone.soft,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final AccountButtonTone tone;

  static ButtonStyle _style(AccountButtonTone tone) => AppTheme.focusRinged(
        FilledButton.styleFrom(
          backgroundColor: tone == AccountButtonTone.danger
              ? AppColors.windowClose
              : Colors.white.withValues(alpha: 0.1),
          foregroundColor: switch (tone) {
            AccountButtonTone.soft => AppColors.textPrimary,
            AccountButtonTone.softDanger => AppColors.error,
            AccountButtonTone.danger => AppColors.onAccent,
          },
          disabledBackgroundColor: Colors.white.withValues(alpha: 0.05),
          disabledForegroundColor: AppColors.textMuted,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        restOnTv: tone == AccountButtonTone.danger ? null : FocusFill.glass,
      );

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return TvFocusable(
      enabled: onPressed != null,
      onSelect: onPressed,
      focusScale: 1,
      child: icon == null
          ? FilledButton(style: _style(tone), onPressed: onPressed, child: text)
          : FilledButton.icon(
              style: _style(tone),
              onPressed: onPressed,
              icon: Icon(icon, size: 17),
              label: text,
            ),
    );
  }
}

/// Une carte courte : son titre en haut, ses lignes réparties jusqu'en bas
/// quand la page lui donne plus de hauteur que son contenu.
class AccountCard extends StatelessWidget {
  const AccountCard({
    super.key,
    this.icon,
    required this.title,
    this.trailing,
    required this.children,
  });

  final IconData? icon;
  final String title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    return SettingsCard(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: AppColors.textSecondary),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: AppType.callout,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ]),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// Une ligne d'attente ou d'erreur dans une carte courte.
class AccountNote extends StatelessWidget {
  const AccountNote(this.message, {super.key, this.icon, this.color});
  final String message;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: color ?? AppColors.textSecondary),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.subhead,
                height: 1.35,
              ),
            ),
          ),
        ]),
      );
}

class AccountWaiting extends StatelessWidget {
  const AccountWaiting({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
}
