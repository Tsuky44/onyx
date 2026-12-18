import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../widgets/global/profile_disc.dart';
import '../../auth/user_choice_screen.dart';
import '../settings_sections.dart';
import 'edit_profile_dialog.dart';
import 'settings_ui.dart';

/// Le rôle du compte sur le serveur actif, tel que les paramètres le disent.
String accountRoleLabel(AuthProvider auth) => auth.isOwner
    ? tr('Propriétaire')
    : auth.permissions.isAdmin
        ? tr('Administrateur')
        : auth.currentUser?.isChild ?? false
            ? tr('Enfant')
            : tr('Membre');

/// La carte du haut de « Mon compte », seule sur sa rangée et aussi basse
/// que son contenu : qui est connecté, sur quel serveur et depuis quand, les deux chemins qu'on prend depuis là — modifier son
/// profil, en changer —, et sur un écran large le mois en trois chiffres,
/// qui mène à « Mes stats ».
class AccountProfileCard extends StatelessWidget {
  const AccountProfileCard({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final account = auth.activeServer;
    final user = auth.currentUser;
    final name = user?.username ?? account?.username ?? '';
    final server = account?.displayName ?? '';
    final since = user?.createdAt;
    final layout = SettingsLayout.maybeOf(context);
    final details = [
      if (server.isNotEmpty) server,
      if (since != null)
        tr('sur Onyx depuis {0}', [LocaleFormats.monthYear(since)]),
      if (user?.profileLocked ?? false) tr('profil protégé par un code'),
    ].join(' · ');

    return SettingsCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        final identity = Row(
          children: [
            _EditableDisc(
              size: wide ? 72 : 64,
              child: account != null
                  ? ProfileDisc(account: account, size: wide ? 72 : 64)
                  : UserAvatar(name, size: wide ? 72 : 64),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: AppType.title2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                        ),
                      ),
                      _RolePill(accountRoleLabel(auth)),
                    ],
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      details,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.subhead,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TvFocusable(
                        onSelect: () => showEditProfileDialog(context),
                        child: FilledButton(
                          onPressed: () => showEditProfileDialog(context),
                          child: Text(tr('Modifier le profil')),
                        ),
                      ),
                      TvFocusable(
                        onSelect: () => _switchProfile(context),
                        child: OutlinedButton(
                          onPressed: () => _switchProfile(context),
                          child: Text(tr('Changer de profil')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
        if (!wide || layout == null) return identity;
        return Row(
          children: [
            Expanded(child: identity),
            Container(
              width: 1,
              height: 64,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              color: AppColors.textPrimary.withValues(alpha: 0.08),
            ),
            _MonthSummary(
              onOpen: () => layout.openSection(SettingsSections.myStats),
            ),
          ],
        );
      }),
    );
  }

  /// « Qui regarde ? » couvre tout l'écran, comme au lancement : on y choisit
  /// pour toute l'app.
  static void _switchProfile(BuildContext context) {
    Navigator.of(context, rootNavigator: true)
        .push(MaterialPageRoute(builder: (_) => const UserChoiceScreen()));
  }
}

/// La pastille, avec le crayon qui ouvre « Modifier le profil ».
class _EditableDisc extends StatelessWidget {
  const _EditableDisc({required this.size, required this.child});
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -4,
          bottom: -4,
          child: Tooltip(
            message: tr('Modifier le profil'),
            child: Material(
              color: AppColors.textPrimary,
              shape: const CircleBorder(
                  side: BorderSide(color: AppColors.surface, width: 3)),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => showEditProfileDialog(context),
                child: const Padding(
                  padding: EdgeInsets.all(7),
                  child: Icon(Icons.edit_rounded,
                      size: 14, color: AppColors.background),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RolePill extends StatelessWidget {
  const _RolePill(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.textPrimary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: AppType.caption,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}

/// Les trente derniers jours en trois chiffres. Ne s'affiche qu'une fois
/// chargé : sans réponse, la carte reste celle du profil.
class _MonthSummary extends StatefulWidget {
  const _MonthSummary({required this.onOpen});
  final VoidCallback onOpen;

  @override
  State<_MonthSummary> createState() => _MonthSummaryState();
}

class _MonthSummaryState extends State<_MonthSummary> {
  PlaybackStats? _stats;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final stats =
          await context.read<ApiClient>().getMyPlaybackStats(days: 30);
      if (mounted) setState(() => _stats = stats);
    } catch (e) {
      // Un résumé, pas une page : « Mes stats » dira l'erreur si on y va.
      debugPrint('AccountProfileCard: month summary: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    if (stats == null) return const SizedBox(width: 200);
    final streak = stats.personal?.streakCurrent;
    return TvFocusable(
      onSelect: widget.onOpen,
      focusScale: 1.0,
      child: Semantics(
        button: true,
        label: tr('Voir mes stats'),
        child: InkWell(
          onTap: widget.onOpen,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('30 derniers jours'),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Figure(
                        formatWatchTime(stats.watchedSeconds), tr('regardées')),
                    const SizedBox(width: 24),
                    _Figure('${stats.episodes}', tr('épisodes')),
                    if (streak != null) ...[
                      const SizedBox(width: 24),
                      _Figure(tr('{0} j', [streak]), tr('d’affilée')),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Voir mes stats'),
                      style: const TextStyle(
                          fontSize: AppType.footnote,
                          fontWeight: FontWeight.w600),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: AppType.title2,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
          Text(
            label,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.caption),
          ),
        ],
      );
}
