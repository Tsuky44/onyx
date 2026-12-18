import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/server_account.dart';
import '../../services/server_status_board.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_type.dart';
import '../../tv/nav/tv_focusable.dart';
import '../../tv/nav/tv_region.dart';
import 'account_menu_choice.dart';
import 'account_menu_row.dart';
import 'account_menu_servers.dart';
import 'profile_disc.dart';

export 'account_menu_choice.dart';

/// Le contenu du menu du compte : les personnes du serveur en tête, puis les
/// actions.
///
/// Changer de personne était le geste le plus fréquent du menu et demandait
/// deux écrans (« Changer d'utilisateur », puis « Qui regarde ? ») : les
/// pastilles sont maintenant dans le menu, celles de « Qui regarde ? » en
/// petit. Le focus y remplit une ligne de blanc à l'encre noire, comme les
/// boutons du lecteur et le dos des affiches.
///
/// Sous la rangée, la partie serveurs ([AccountMenuServers]), repliée à
/// l'ouverture.
class AccountMenuPanel extends StatelessWidget {
  const AccountMenuPanel({
    super.key,
    required this.profiles,
    required this.current,
    required this.serverLabel,
    required this.canAddProfile,
    required this.canLinkDevice,
    required this.onChoice,
    this.otherServers = const [],
    this.pending = const [],
    this.statusBoard,
    this.tvLabel,
    this.hasChildren = false,
    this.retroYear,
    this.scale = 1,
  });

  /// L'année du Rétro quand il est visible (du 1er décembre au 15 janvier) :
  /// une ligne « Mon Rétro » s'ajoute en tête des actions.
  final int? retroYear;

  /// Les personnes de cet appareil sur le serveur actif, l'actif compris.
  final List<ServerAccount> profiles;
  final ServerAccount? current;

  /// Le serveur actif et le rôle qu'on y a : la tête de la partie serveurs.
  final String? serverLabel;

  /// Les autres serveurs de l'appareil, un compte pour chacun, et les
  /// demandes d'accès sans réponse : le contenu de la partie serveurs.
  final List<ServerAccount> otherServers;
  final List<PendingAccessRequest> pending;

  /// Le tableau des états ; celui de l'app quand il est nul.
  final ServerStatusBoard? statusBoard;
  final bool canAddProfile;
  final bool canLinkDevice;
  final ValueChanged<AccountMenuChoice> onChoice;

  /// Ce compte est un parent : une ligne mène à la page de ses enfants.
  final bool hasChildren;

  /// « Piloter un appareil », ou « Appareil piloté : Salon » ; nul, pas de
  /// ligne (sur une télé, qui ne pilote rien).
  final String? tvLabel;

  /// Ce que le menu prend en plus sur un téléviseur, lu de plus loin.
  final double scale;

  /// La largeur du menu, avant [scale].
  static const double width = 296;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    // Au moins une ligne a le focus à l'ouverture : la personne en cours, et
    // à défaut la première ligne.
    final profileFocused = profiles.any((p) => p.id == current?.id);
    return Container(
      width: width * s,
      padding: EdgeInsets.all(10 * s),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(18 * s),
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 32 * s,
            offset: Offset(0, 12 * s),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (profiles.isNotEmpty || canAddProfile) ...[
            SizedBox(height: 6 * s),
            TvRegion.rail(
              entersAtStart: false,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8 * s,
                runSpacing: 10 * s,
                children: [
                  for (final account in profiles)
                    _ProfileChip(
                      account: account,
                      current: account.id == current?.id,
                      scale: s,
                      onSelect: () => onChoice(AccountMenuProfile(account)),
                    ),
                  if (canAddProfile)
                    _AddChip(
                      scale: s,
                      onSelect: () => onChoice(AccountMenuAction.addProfile),
                    ),
                ],
              ),
            ),
          ],
          AccountMenuHairline(scale: s),
          AccountMenuServers(
            active: current,
            activeLabel: serverLabel,
            others: otherServers,
            pending: pending,
            board: statusBoard,
            scale: s,
            onChoice: onChoice,
          ),
          AccountMenuHairline(scale: s),
          TvRegion.list(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (retroYear case final year?)
                  AccountMenuRow(
                    icon: AppIcons.isNew,
                    label: tr('Mon Rétro {0}', [year]),
                    scale: s,
                    first: !profileFocused,
                    onSelect: () => onChoice(AccountMenuAction.retro),
                  ),
                AccountMenuRow(
                  icon: AppIcons.switchUser,
                  label: tr('Gérer les profils'),
                  scale: s,
                  first: !profileFocused && retroYear == null,
                  onSelect: () => onChoice(AccountMenuAction.manageProfiles),
                ),
                AccountMenuRow(
                  icon: AppIcons.watchParty,
                  label: tr('Rejoindre une séance'),
                  scale: s,
                  onSelect: () => onChoice(AccountMenuAction.watchParty),
                ),
                if (tvLabel case final label?)
                  AccountMenuRow(
                    icon: AppIcons.devices,
                    label: label,
                    scale: s,
                    onSelect: () => onChoice(AccountMenuAction.controlTv),
                  ),
                if (hasChildren)
                  AccountMenuRow(
                    icon: AppIcons.child,
                    label: tr('Mes enfants'),
                    scale: s,
                    onSelect: () => onChoice(AccountMenuAction.children),
                  ),
                AccountMenuRow(
                  icon: AppIcons.settings,
                  label: tr('Paramètres'),
                  scale: s,
                  onSelect: () => onChoice(AccountMenuAction.settings),
                ),
                if (canLinkDevice)
                  AccountMenuRow(
                    icon: AppIcons.scan,
                    label: tr('Connecter un appareil'),
                    scale: s,
                    onSelect: () => onChoice(AccountMenuAction.linkDevice),
                  ),
                AccountMenuHairline(scale: s),
                AccountMenuRow(
                  icon: AppIcons.signOut,
                  label: tr('Se déconnecter'),
                  scale: s,
                  destructive: true,
                  onSelect: () => onChoice(AccountMenuAction.signOut),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La taille d'une pastille de la rangée, avant l'échelle du menu.
const double _chipSize = 48;

/// Une personne de la rangée : sa pastille et son nom. Celle en cours porte
/// un liseré blanc et reçoit le focus à l'ouverture.
class _ProfileChip extends StatefulWidget {
  const _ProfileChip({
    required this.account,
    required this.current,
    required this.scale,
    required this.onSelect,
  });

  final ServerAccount account;
  final bool current;
  final double scale;
  final VoidCallback onSelect;

  @override
  State<_ProfileChip> createState() => _ProfileChipState();
}

class _ProfileChipState extends State<_ProfileChip> {
  bool _lit = false;

  @override
  Widget build(BuildContext context) {
    final size = _chipSize * widget.scale;
    final radius = ProfileDisc.radiusFor(size);
    final name = widget.account.username;
    return _ChipFrame(
      caption: name,
      bright: widget.current || _lit,
      scale: widget.scale,
      child: Semantics(
        button: true,
        selected: widget.current,
        label: widget.current
            ? tr('{0}, en cours', [name])
            : tr('Regarder en tant que {0}', [name]),
        excludeSemantics: true,
        child: TvFocusable(
          autofocus: widget.current,
          entry: widget.current,
          borderRadius: radius,
          focusScale: 1.08,
          onSelect: widget.onSelect,
          onFocusChange: (focused) => setState(() => _lit = focused),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _lit = true),
            onExit: (_) => setState(() => _lit = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onSelect,
              child: Container(
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: widget.current
                        ? AppColors.textPrimary
                        : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: ProfileDisc(account: widget.account, size: size),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Ajouter » : la pastille vide au bout de la rangée.
class _AddChip extends StatefulWidget {
  const _AddChip({required this.scale, required this.onSelect});

  final double scale;
  final VoidCallback onSelect;

  @override
  State<_AddChip> createState() => _AddChipState();
}

class _AddChipState extends State<_AddChip> {
  bool _lit = false;

  @override
  Widget build(BuildContext context) {
    final size = _chipSize * widget.scale;
    final radius = ProfileDisc.radiusFor(size);
    final label = tr('Ajouter');
    return _ChipFrame(
      caption: label,
      bright: _lit,
      scale: widget.scale,
      child: Semantics(
        button: true,
        label: tr('Ajouter un profil'),
        excludeSemantics: true,
        child: TvFocusable(
          borderRadius: radius,
          focusScale: 1.08,
          onSelect: widget.onSelect,
          onFocusChange: (focused) => setState(() => _lit = focused),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _lit = true),
            onExit: (_) => setState(() => _lit = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onSelect,
              child: AnimatedContainer(
                duration: AppMotion.fade(context, AppMotion.micro),
                curve: AppMotion.curve,
                width: size,
                height: size,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: Colors.white.withValues(alpha: _lit ? 0.12 : 0.04),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.2),
                  ),
                ),
                child: Icon(
                  AppIcons.add,
                  size: 22 * widget.scale,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Une pastille et son nom dessous, sur une largeur fixe pour que les noms
/// longs ne décalent pas la rangée.
class _ChipFrame extends StatelessWidget {
  const _ChipFrame({
    required this.child,
    required this.caption,
    required this.bright,
    required this.scale,
  });

  final Widget child;
  final String caption;
  final bool bright;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: (_chipSize + 8) * scale,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          SizedBox(height: 6 * scale),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: bright ? AppColors.textPrimary : AppColors.textSecondary,
              fontSize: AppType.caption * scale,
              fontWeight: bright ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
