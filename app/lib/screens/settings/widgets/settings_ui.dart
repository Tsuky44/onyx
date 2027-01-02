import 'package:dio/dio.dart' show DioException;
import 'package:material_ui/material_ui.dart';

import '../../../models/server_activity.dart';
import '../../../services/notices/notices.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import 'settings_card.dart';
import 'settings_scope.dart';
import 'settings_tile.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../../../theme/app_icons.dart';

export 'settings_card.dart';
export 'settings_choice_tile.dart';
export 'settings_segmented.dart';
export 'settings_tile.dart';

export 'settings_page.dart';
export 'settings_scope.dart';

/// Les briques des paramètres : une page, des groupes en carte, des lignes.
///
/// Toutes les catégories sont faites des mêmes pièces, pour qu'aucune ne
/// ressemble à un formulaire posé là : un titre, une phrase qui dit à quoi sert
/// la page, puis des groupes nommés dont les lignes se lisent d'un coup d'œil.

/// Un groupe nommé de lignes, dans une carte.
///
/// L'en-tête est dans la carte : une pastille d'icône, le titre, et dessous
/// à qui le réglage s'applique ([scope]) ou une ligne d'explication
/// ([subtitle]). Posé dans une [SettingsCardRow], le groupe prend la hauteur
/// de sa voisine et son fond la remplit.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    this.title,
    this.icon,
    this.scope,
    this.subtitle,
    this.footer,
    this.trailing,
    required this.children,
    this.padded = false,
    this.dividerIndent = 16,
  });

  /// Le retrait du filet entre deux lignes, depuis le bord du texte.
  final double dividerIndent;

  final String? title;

  /// La pastille de l'en-tête : ce dont parle le groupe.
  final IconData? icon;

  /// À qui s'appliquent ses réglages, dit sous le titre (ADR-0100).
  final SettingsScope? scope;

  /// Une ligne sous le titre, quand ce n'est pas la portée qu'il faut dire.
  final String? subtitle;
  final String? footer;
  final Widget? trailing;
  final List<Widget> children;

  /// Pour un contenu libre (formulaire, graphique) plutôt qu'une liste de lignes.
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 && !padded) {
        rows.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: dividerIndent,
            endIndent: 16,
            color: Colors.white.withValues(alpha: 0.06),
          ),
        );
      }
      rows.add(children[i]);
    }
    final hasHeader = title != null || trailing != null || icon != null;
    final line = subtitle ?? scope?.label;

    return SettingsCard(
      padding: EdgeInsets.fromLTRB(4, hasHeader ? 16 : 4, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasHeader)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child:
                          Icon(icon, size: 18, color: AppColors.textSecondary),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title ?? '',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: AppType.callout,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (line != null) ...[
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              if (subtitle == null && scope != null) ...[
                                Icon(scope!.icon,
                                    size: 12, color: AppColors.textSecondary),
                                const SizedBox(width: 5),
                              ],
                              Flexible(
                                child: Text(
                                  line,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: AppType.footnote,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          if (padded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            )
          else
            ...rows,
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                footer!,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.footnote,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// La pastille d'icône d'une ligne.
class SettingsIcon extends StatelessWidget {
  const SettingsIcon(this.icon, {super.key, this.color, this.size = 34});

  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? AppColors.textSecondary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      child: Icon(icon, size: size * 0.59, color: tint),
    );
  }
}

class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.dense = false,
  });

  final bool dense;
  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: icon,
      dense: dense,
      title: title,
      subtitle: subtitle,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      showChevron: false,
      trailing: Switch(value: value, onChanged: onChanged),
    );
  }
}

/// Une petite étiquette de statut.
class SettingsPill extends StatelessWidget {
  const SettingsPill(this.label, {super.key, this.color, this.icon});

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: tint),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: tint,
              fontSize: AppType.caption,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

Color playMethodColor(PlayMethod method) => switch (method) {
      PlayMethod.direct => AppColors.success,
      PlayMethod.directStream => AppColors.primary,
      PlayMethod.transcode => AppColors.warning,
      PlayMethod.local => AppColors.textSecondary,
    };

/// Un chiffre clé : « 42 h — Temps de visionnage ».
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.hint,
    this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? hint;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // L'accent reste au focus et à la progression : une icône de chiffre est
    // grise, sauf quand sa couleur dit quelque chose ([color]).
    final tint = color ?? AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: tint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: AppType.title1,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
              ),
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: AppType.footnote,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Des tuiles de chiffres qui passent de 4 à 2 colonnes selon la largeur.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children, this.wideColumns = 4});

  final List<Widget> children;

  /// Les colonnes d'une page large. À 6, les chiffres tiennent sur une
  /// rangée d'écran de bureau et passent à trois par ligne en dessous.
  final int wideColumns;

  @override
  Widget build(BuildContext context) {
    final gap = SettingsDensity.gapOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final columns = wideColumns > 4
              ? (width >= 960
                  ? wideColumns
                  : width >= 640
                      ? 3
                      : 2)
              : (width >= 640 ? wideColumns : 2);
          // Les tuiles d'une même grille restent un peu plus serrées que les
          // cartes, sauf sur une page déjà serrée.
          final spacing = gap < 16 ? gap : 16.0;
          final tile = (width - spacing * (columns - 1)) / columns;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final child in children) SizedBox(width: tile, child: child),
            ],
          );
        },
      ),
    );
  }
}

/// Une ligne de texte discrète quand un groupe n'a rien à montrer.
class SettingsEmptyNote extends StatelessWidget {
  const SettingsEmptyNote(this.message, {super.key, this.icon});

  final String message;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon ?? Icons.inbox_outlined,
            size: 18,
            color: AppColors.textMuted,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: AppType.subhead,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsLoading extends StatelessWidget {
  const SettingsLoading({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
}

enum BannerTone { error, success, info }

class SettingsBanner extends StatelessWidget {
  const SettingsBanner(this.message, {super.key, this.tone = BannerTone.info});

  final String message;
  final BannerTone tone;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (tone) {
      BannerTone.error => (AppColors.error, Icons.error_outline_rounded),
      BannerTone.success => (AppColors.success, Icons.check_circle_outline),
      BannerTone.info => (AppColors.primary, Icons.info_outline_rounded),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un avatar à l'initiale, teinté d'après le nom pour que deux comptes ne se
/// confondent pas dans une liste.
class UserAvatar extends StatelessWidget {
  const UserAvatar(this.name,
      {super.key, this.size = 36, this.rounded = false});

  final String name;
  final double size;

  /// Un carré aux coins arrondis plutôt qu'un disque : l'avatar des listes de
  /// comptes d'administration.
  final bool rounded;

  static const _palette = [
    AppColors.accent,
    Color(0xFF30D158),
    Color(0xFFFF9F0A),
    Color(0xFFBF5AF2),
    Color(0xFFFF375F),
    Color(0xFF64D2FF),
  ];

  @override
  Widget build(BuildContext context) {
    final tint = name.isEmpty
        ? AppColors.textMuted
        : _palette[
            name.codeUnits.fold<int>(0, (a, b) => a + b) % _palette.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: rounded ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: rounded ? BorderRadius.circular(size * 0.3) : null,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint.withValues(alpha: 0.55), tint.withValues(alpha: 0.25)],
        ),
      ),
      child: Text(
        name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// La réponse d'un réglage, par le service des messages (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
void showSettingsSnack(
  BuildContext context,
  String message, {
  bool error = false,
}) {
  Notices.confirm(message, error: error);
}

/// Le message du serveur quand il en donne un, sinon [fallback].
String settingsErrorText(Object error, String fallback) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map && data['error'] != null) return data['error'].toString();
    if (error.response?.statusCode == 404) {
      return tr(
        'Ce serveur est trop ancien pour cette fonction. Mettez-le à jour.',
      );
    }
  }
  return fallback;
}

Future<bool> confirmSettingsAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = true,
}) async {
  return showOnyxConfirm(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    destructive: destructive,
    icon: destructive ? AppIcons.delete : AppIcons.info,
  );
}

/// « à l'instant », « il y a 5 min », « hier à 21:04 », « 12/09 à 18:30 ».
String relativeTime(DateTime moment, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final elapsed = reference.difference(moment);
  String clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (elapsed.inSeconds < 60) return tr('à l’instant');
  if (elapsed.inMinutes < 60) return tr('il y a {0} min', [elapsed.inMinutes]);
  final today = DateTime(reference.year, reference.month, reference.day);
  final day = DateTime(moment.year, moment.month, moment.day);
  if (day == today) return tr('aujourd’hui à {0}', [clock(moment)]);
  if (today.difference(day).inDays == 1) {
    return tr('hier à {0}', [clock(moment)]);
  }
  if (today.difference(day).inDays < 7) {
    return tr('il y a {0} jours', [today.difference(day).inDays]);
  }
  return '${moment.day.toString().padLeft(2, '0')}/${moment.month.toString().padLeft(2, '0')}/${moment.year}';
}

/// « lundi 14 septembre » / « Monday, September 14 ».
String formatDay(DateTime day, {bool capitalize = false}) {
  final label = LocaleFormats.weekdayDate(day);
  return capitalize ? label[0].toUpperCase() + label.substring(1) : label;
}

/// « 14 sept. » / « Sep 14 » : une date courte pour les axes de graphique.
String formatShortDate(DateTime day) => LocaleFormats.shortDate(day);

/// « 42 h 10 », « 35 min » : un temps de visionnage.
String formatWatchTime(int seconds) {
  if (seconds < 60) return '${seconds}s';
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  if (hours == 0) return '$minutes min';
  if (hours >= 100 || minutes == 0) return '$hours h';
  return '$hours h ${minutes.toString().padLeft(2, '0')}';
}

/// L'icône qui ressemble à l'appareil qu'une application annonce.
IconData deviceIconFor(String client) {
  final c = client.toLowerCase();
  if (c.contains('tv') || c.contains('webos') || c.contains('tizen')) {
    return Icons.tv_rounded;
  }
  if (c.contains('android') || c.contains('ios')) {
    return Icons.smartphone_rounded;
  }
  if (c.contains('web')) return Icons.language_rounded;
  if (c.contains('macos')) return Icons.laptop_mac_rounded;
  if (c.contains('windows') || c.contains('linux')) {
    return Icons.desktop_windows_rounded;
  }
  return Icons.devices_other_rounded;
}
