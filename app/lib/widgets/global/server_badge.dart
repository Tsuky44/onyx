import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/server_account.dart';
import '../../services/server_status_board.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_type.dart';

/// La pastille d'un serveur : son initiale sur une teinte tirée de son
/// identité, pour qu'on le reconnaisse du menu du compte au centre des
/// serveurs. Grisée quand il ne répond pas.
class ServerBadge extends StatelessWidget {
  const ServerBadge({
    super.key,
    required this.account,
    required this.size,
    this.dimmed = false,
  });

  final ServerAccount account;
  final double size;
  final bool dimmed;

  /// La teinte du serveur : la même pour tous ses comptes, puisqu'elle vient
  /// de son identité (ou de son adresse, à défaut), pas du nom de la personne.
  static Color tintOf(ServerAccount account) {
    final seed = (account.serverId ?? account.url)
        .codeUnits
        .fold<int>(0, (sum, unit) => (sum * 31 + unit) & 0x7fffffff);
    return AppColors.profileTints[seed % AppColors.profileTints.length];
  }

  @override
  Widget build(BuildContext context) {
    final name = account.displayName;
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dimmed ? AppColors.border : tintOf(account),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: dimmed ? AppColors.textSecondary : AppColors.textPrimary,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Le point d'état d'un serveur : plein et vert quand il répond, un anneau
/// gris quand il ne répond pas ou qu'on ne le sait pas encore.
class ServerStatusDot extends StatelessWidget {
  const ServerStatusDot({super.key, required this.status, this.size = 8});

  final ServerStatus? status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final online = status?.online ?? false;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: online ? AppColors.success : Colors.transparent,
        border: online
            ? null
            : Border.all(color: AppColors.textSecondary, width: 1.5),
      ),
    );
  }
}

/// « En ligne · 12 ms », « Hors ligne », « Vérification… » : la ligne d'état
/// d'un serveur, la même dans le menu et dans le centre.
String serverStatusText(ServerStatus? status, {required bool checking}) {
  if (status == null) {
    return checking ? tr('Vérification…') : tr('État inconnu');
  }
  if (!status.online) return tr('Hors ligne');
  final latency = status.latency;
  if (latency == null) return tr('En ligne');
  return tr('En ligne · {0} ms', [latency.inMilliseconds]);
}

/// La ligne d'état et son point, côte à côte, à la taille d'une légende.
class ServerStatusLine extends StatelessWidget {
  const ServerStatusLine({
    super.key,
    required this.status,
    required this.checking,
    this.suffix,
    this.fontSize = AppType.footnote,
  });

  final ServerStatus? status;
  final bool checking;

  /// Ce qui suit l'état sur la même ligne (le nom de la personne).
  final String? suffix;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final text = serverStatusText(status, checking: checking);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ServerStatusDot(status: status, size: fontSize * 0.6),
        SizedBox(width: fontSize * 0.45),
        Flexible(
          child: Text(
            suffix == null ? text : '$text · $suffix',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: fontSize,
            ),
          ),
        ),
      ],
    );
  }
}
