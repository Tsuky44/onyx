import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../models/profile_avatar.dart';
import '../../../../models/server_account.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../widgets/global/profile_disc.dart';
import '../settings_ui.dart';

/// Quelqu'un du serveur, avec l'image qu'il s'est choisie : sa photo, son
/// avatar de la galerie, ou son initiale.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.userId,
    required this.name,
    required this.avatar,
    this.size = 42,
  });

  final int userId;
  final String name;

  /// `User.avatar`, tel que le serveur le donne.
  final String avatar;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (ProfileAvatar.parse(avatar) is InitialAvatar) {
      return UserAvatar(name, size: size);
    }
    final active = context.read<ApiClient>().servers.active;
    if (active == null) return UserAvatar(name, size: size);
    return ClipOval(
      child: ProfileDisc(
        size: size,
        // La photo de quelqu'un d'autre se lit avec la session ouverte ici :
        // l'identité du compte actif, le numéro de la personne.
        account: ServerAccount(
          id: active.id,
          url: active.url,
          username: name,
          userId: userId,
          avatar: avatar,
        ),
      ),
    );
  }
}

/// Le point vert d'une personne en ligne, posé au coin de [child] : un anneau
/// s'en échappe lentement tant que [pulsing].
class OnlineBadge extends StatefulWidget {
  const OnlineBadge({
    super.key,
    required this.child,
    this.behind = AppColors.surface,
    this.pulsing = true,
  });

  final Widget child;

  /// La couleur sous la pastille, qui la détache de l'avatar.
  final Color behind;
  final bool pulsing;

  @override
  State<OnlineBadge> createState() => _OnlineBadgeState();
}

class _OnlineBadgeState extends State<OnlineBadge>
    with SingleTickerProviderStateMixin {
  static const double _size = 13;

  late final AnimationController _ring =
      AnimationController(vsync: this, duration: AppMotion.ambient);

  // Un anneau sans fin redessine son coin à chaque image : arrêté en mode
  // léger (ADR-0086).
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(OnlineBadge old) {
    super.didUpdateWidget(old);
    _follow();
  }

  void _follow() {
    if (!widget.pulsing || AppMotion.reduced(context)) {
      _ring.stop();
      _ring.value = 1;
    } else if (!_ring.isAnimating) {
      _ring.repeat();
    }
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        widget.child,
        Positioned(
          right: -1,
          bottom: -1,
          child: RepaintBoundary(
            child: CustomPaint(
              size: const Size.square(_size),
              painter: _BadgePainter(_ring, widget.behind),
            ),
          ),
        ),
      ],
    );
  }
}

class _BadgePainter extends CustomPainter {
  _BadgePainter(this.ring, this.behind) : super(repaint: ring);

  final Animation<double> ring;
  final Color behind;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    // L'anneau sort pendant les deux premiers tiers, puis se repose.
    final t = Curves.easeOut.transform((ring.value / 0.66).clamp(0.0, 1.0));
    if (t < 1) {
      canvas.drawCircle(
        center,
        radius * (0.8 + t),
        Paint()..color = AppColors.success.withValues(alpha: 0.45 * (1 - t)),
      );
    }
    canvas
      ..drawCircle(center, radius, Paint()..color = behind)
      ..drawCircle(center, radius - 2, Paint()..color = AppColors.success);
  }

  @override
  bool shouldRepaint(_BadgePainter old) => old.behind != behind;
}
