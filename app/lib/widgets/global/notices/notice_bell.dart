import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/my_request.dart';
import '../../../models/server_notice.dart';
import '../../../navigation/notice_opener.dart';
import '../../../navigation/settings_navigation.dart';
import '../../../screens/settings/settings_sections.dart';
import '../../../services/notices/notices.dart';
import '../../../services/notices/server_bell_feed.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../account_menu_route.dart';
import '../glass_chrome.dart';
import 'notice_panel.dart';

/// La cloche de la barre du haut : ce qui est arrivé sans geste (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche). Une pastille compte
/// ce qui n'a pas été lu, sur cet appareil et chez le serveur ; une annonce
/// qui y entre la fait osciller.
class NoticeBell extends StatefulWidget {
  const NoticeBell({super.key, this.size = 34, this.center, this.feed});

  final double size;

  /// Pour les tests ; [NoticeCenter.instance] sinon.
  final NoticeCenter? center;

  /// Pour les tests ; [ServerBellFeed.instance] sinon.
  final ServerBellFeed? feed;

  /// Où les annonces vont se poser : la cloche visible, dans le repère de
  /// l'écran, ou nul s'il n'y en a pas (écran de connexion, réglages
  /// plein écran).
  static Rect? visibleRect() {
    for (final key in _NoticeBellState._mounted.reversed) {
      final box = key.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        final origin = box.localToGlobal(Offset.zero);
        final rect = origin & box.size;
        if (rect.width > 0 && rect.height > 0) return rect;
      }
    }
    return null;
  }

  @override
  State<NoticeBell> createState() => _NoticeBellState();
}

class _NoticeBellState extends State<NoticeBell>
    with SingleTickerProviderStateMixin {
  /// Les cloches montées, la plus récente en dernier : l'en-tête d'un
  /// téléphone et celui du bureau ne coexistent pas, mais une page posée
  /// par-dessus peut en garder une sous elle.
  static final List<GlobalKey> _mounted = [];

  final GlobalKey _key = GlobalKey(debugLabel: 'notice-bell');
  late final AnimationController _swing = AnimationController(
    vsync: this,
    duration: AppMotion.flip,
  );
  late int _landings;

  NoticeCenter get _center => widget.center ?? NoticeCenter.instance;
  late final ServerBellFeed _feed = widget.feed ?? ServerBellFeed.instance;

  @override
  void initState() {
    super.initState();
    _mounted.add(_key);
    _landings = _center.landings;
    _center.addListener(_changed);
    _feed.addListener(_changed);
  }

  @override
  void didUpdateWidget(NoticeBell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.center ?? NoticeCenter.instance;
    if (previous != _center) {
      previous.removeListener(_changed);
      _center.addListener(_changed);
      _landings = _center.landings;
    }
  }

  void _changed() {
    if (!mounted) return;
    final landings = _center.landings;
    if (landings != _landings) {
      _landings = landings;
      if (!AppMotion.reduced(context)) _swing.forward(from: 0);
    }
    setState(() {});
  }

  Future<void> _open() async {
    final center = _center;
    final feed = _feed;
    final choice = await showAnchoredPanel<NoticePanelChoice>(
      context: context,
      anchorKey: _key,
      panel: (scale, pick) => NoticePanel(
        center: center,
        feed: feed,
        scale: scale,
        onChoice: pick,
        onDecide: (notice, action, {reason}) => NoticeOpener.decideRequest(
          context,
          NoticeTarget.of(notice),
          action == NoticeAction.approve
              ? RequestModeration.approve
              : RequestModeration.decline,
          reason: reason,
        ),
      ),
    );
    switch (choice) {
      case NoticePanelOpen(:final line, :final action):
        final notice = line.notice;
        if (notice == null) {
          line.entry!.onOpen?.call();
        } else {
          feed.onOpen?.call(notice, action: action);
        }
      case NoticePanelSettings():
        if (mounted) {
          openSettings(context, section: SettingsSections.notifications);
        }
      case null:
        break;
    }
  }

  @override
  void dispose() {
    _mounted.remove(_key);
    _center.removeListener(_changed);
    _feed.removeListener(_changed);
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unread = _center.unread + _feed.unread;
    final size = widget.size;
    final label = unread == 0
        ? tr('Notifications')
        : tr('Notifications, {0} non lues', [unread]);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: label,
        child: Semantics(
          label: label,
          button: true,
          excludeSemantics: true,
          child: GlassIconButton(
            key: _key,
            size: size,
            onTap: _open,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: _swing,
                  builder: (context, child) => Transform.rotate(
                    // Une cloche qu'on secoue : trois battements qui
                    // s'amortissent, pendus à son anneau.
                    angle: math.sin(_swing.value * math.pi * 6) *
                        0.32 *
                        (1 - _swing.value),
                    alignment: Alignment.topCenter,
                    child: child,
                  ),
                  child: Icon(
                    AppIcons.bell,
                    size: size * 0.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (unread > 0)
                  Positioned(
                    top: -size * 0.12,
                    right: -size * 0.12,
                    child: _Badge(count: unread, size: size * 0.46),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La pastille du compte, qui gonfle à chaque nouveau chiffre.
class _Badge extends StatelessWidget {
  const _Badge({required this.count, required this.size});

  final int count;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = count > 9 ? '9+' : '$count';
    return TweenAnimationBuilder<double>(
      key: ValueKey(count),
      tween: Tween<double>(begin: 1.4, end: 1),
      duration: AppMotion.move(context, AppMotion.emphasis),
      curve: AppMotion.curve,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        constraints: BoxConstraints(minWidth: size, minHeight: size),
        padding: EdgeInsets.symmetric(horizontal: size * 0.2),
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(size / 2),
          border: Border.all(color: AppColors.background, width: 1.5),
        ),
        alignment: Alignment.center,
        child: Text(
          text,
          style: TextStyle(
            color: AppColors.onAccent,
            fontSize: size * 0.6,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      ),
    );
  }
}
