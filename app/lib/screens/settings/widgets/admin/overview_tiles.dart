import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/live_activity_watch.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../theme/app_type.dart';
import '../../../../utils/format.dart';
import '../settings_ui.dart';
import 'fill_wrap.dart';
import 'person_avatar.dart';

/// Les chiffres clés en haut de la vue d'ensemble. Ceux du direct suivent
/// [watch], les autres le dernier relevé du serveur.
class OverviewTiles extends StatelessWidget {
  const OverviewTiles({
    super.key,
    required this.server,
    required this.watch,
    required this.week,
    required this.cpu,
  });

  final ServerInfo server;
  final LiveActivityWatch watch;

  /// Les sept derniers jours ; null sans le droit de les lire, ou pas encore
  /// là.
  final PlaybackStats? week;

  /// Les derniers relevés du processeur, entre 0 et 1, le plus ancien
  /// d'abord.
  final List<double> cpu;

  @override
  Widget build(BuildContext context) {
    final gap = SettingsDensity.gapOf(context).clamp(0.0, 16.0);
    return Padding(
      padding: EdgeInsets.only(bottom: SettingsDensity.gapOf(context)),
      child: ListenableBuilder(
        listenable: watch,
        builder: (context, _) => FillWrap(
          gap: gap,
          columnsFor: (width) => width >= 960
              ? 5
              : width >= 640
                  ? 3
                  : 2,
          children: [
            _people(),
            _playing(),
            if (week case final week? when week.daily.isNotEmpty)
              _today(week.daily),
            if (server.cpuUsage != null) _processor(server.cpuUsage!),
            OverviewTile(
              label: tr('Bibliothèque'),
              value: formatBytes(server.libraryBytes),
              hint: tr('{0} films · {1} séries', [server.movies, server.shows]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _people() {
    final online = watch.online;
    if (online == null) {
      return OverviewTile(
        label: tr('Appareils actifs'),
        value: '${server.activeDevices}',
        hint: tr('dernières 24 h'),
      );
    }
    final people = <int, OnlineApp>{
      for (final app in online.reversed) app.userId: app,
    }.values.toList().reversed.toList();
    return OverviewTile(
      label: tr('En ligne'),
      number: people.length,
      hint: trPlural(server.users, 'sur {0} compte', 'sur {0} comptes'),
      aside: people.isEmpty ? null : _Faces(people),
    );
  }

  Widget _playing() {
    final sessions = watch.sessions;
    final count = sessions?.length ?? server.nowPlaying;
    final converted = sessions == null
        ? server.transcodes
        : sessions.where((s) => s.playMethod == PlayMethod.transcode).length;
    return OverviewTile(
      label: tr('En lecture'),
      number: count,
      hint: count == 0
          ? tr('Personne en ce moment')
          : converted == 0
              ? tr('sans transcodage')
              : trPlural(
                  converted, 'dont {0} transcodage', 'dont {0} transcodages'),
      aside: count == 0
          ? null
          : Equalizer(
              moving: sessions?.any((s) => s.advances) ?? false,
            ),
    );
  }

  Widget _today(List<DailyStat> daily) {
    final yesterday =
        daily.length > 1 ? daily[daily.length - 2].watchedSeconds : null;
    return OverviewTile(
      label: tr('Vu aujourd’hui'),
      number: daily.last.watchedSeconds ~/ 60,
      format: (minutes) =>
          minutes == 0 ? '0 min' : formatWatchTime(minutes * 60),
      hint: yesterday == null || yesterday < 60
          ? trPlural(daily.last.plays, '{0} lecture', '{0} lectures')
          : tr('Hier : {0}', [formatWatchTime(yesterday)]),
      aside: _MiniBars([for (final day in daily) day.watchedSeconds]),
    );
  }

  Widget _processor(double usage) => OverviewTile(
        label: tr('Processeur'),
        number: (usage * 100).round(),
        format: (percent) => '$percent %',
        hint: tr('{0} cœurs', [server.cpus]),
        aside: cpu.length < 2 ? null : _Sparkline(cpu),
      );
}

/// Un chiffre clé : son nom, sa valeur à côté d'un petit dessin, et une ligne
/// qui le situe. Les valeurs entières ([number]) défilent jusqu'à la nouvelle.
class OverviewTile extends StatelessWidget {
  const OverviewTile({
    super.key,
    required this.label,
    required this.hint,
    this.value,
    this.number,
    this.format,
    this.aside,
  }) : assert(value != null || number != null);

  final String label;
  final String hint;
  final String? value;
  final int? number;
  final String Function(int value)? format;
  final Widget? aside;

  @override
  Widget build(BuildContext context) {
    final number = this.number;
    final format = this.format ?? (int value) => '$value';
    Text shown(String text) => Text(
          text,
          maxLines: 1,
          style: const TextStyle(
            fontSize: AppType.display,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.9,
            height: 1.15,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        );
    return Semantics(
      container: true,
      label: label,
      value: '${value ?? format(number!)}, $hint',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: number == null
                            ? shown(value!)
                            : TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: number.toDouble()),
                                duration:
                                    AppMotion.move(context, AppMotion.unfold),
                                curve: AppMotion.curve,
                                builder: (_, v, __) =>
                                    shown(format(v.round())),
                              ),
                      ),
                    ),
                    if (aside != null) ...[const SizedBox(width: 8), aside!],
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.footnote,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les premières personnes en ligne, leurs avatars à demi superposés.
class _Faces extends StatelessWidget {
  const _Faces(this.people);

  final List<OnlineApp> people;

  static const double _size = 28;
  static const double _step = 20;
  static const int _most = 4;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(_most).toList();
    return SizedBox(
      width: _size + 4 + _step * (shown.length - 1),
      height: _size + 4,
      child: Stack(
        children: [
          for (final (i, person) in shown.indexed)
            Positioned(
              left: i * _step,
              child: Container(
                key: ValueKey(person.userId),
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                child: PersonAvatar(
                  userId: person.userId,
                  name: person.username,
                  avatar: person.avatar,
                  size: _size,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Trois barres qui dansent tant qu'une lecture avance.
class Equalizer extends StatefulWidget {
  const Equalizer({super.key, required this.moving});

  final bool moving;

  @override
  State<Equalizer> createState() => _EqualizerState();
}

class _EqualizerState extends State<Equalizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _beat =
      AnimationController(vsync: this, duration: AppMotion.ambient);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(Equalizer old) {
    super.didUpdateWidget(old);
    _follow();
  }

  // Comme le voyant du direct : arrêtées quand tout est en pause, et en mode
  // léger (ADR-0086).
  void _follow() {
    if (!widget.moving || AppMotion.reduced(context)) {
      _beat.stop();
    } else if (!_beat.isAnimating) {
      _beat.repeat();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          size: const Size(21, 24),
          painter: _EqualizerPainter(
            _beat,
            widget.moving ? AppColors.success : AppColors.textMuted,
          ),
        ),
      );
}

class _EqualizerPainter extends CustomPainter {
  _EqualizerPainter(this.beat, this.color) : super(repaint: beat);

  final Animation<double> beat;
  final Color color;

  /// Combien de fois chaque barre monte et descend pendant un tour. Des
  /// nombres entiers : le tour suivant reprend là où celui-ci finit.
  static const _rates = [2, 3, 4];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final (i, rate) in _rates.indexed) {
      final wave = math.sin(2 * math.pi * rate * beat.value + i * 1.7);
      final height = size.height * (0.6 + 0.38 * wave);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * 8.0, size.height - height, 5, height),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualizerPainter old) => old.color != color;
}

/// Les sept derniers jours en quelques traits, aujourd'hui en couleur.
class _MiniBars extends StatelessWidget {
  const _MiniBars(this.values);

  final List<int> values;

  @override
  Widget build(BuildContext context) {
    final most = values.fold<int>(1, math.max);
    return SizedBox(
      height: 28,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, value) in values.indexed) ...[
            if (i > 0) const SizedBox(width: 2),
            Container(
              width: 5,
              height: math.max(2, 28 * value / most),
              decoration: BoxDecoration(
                color: i == values.length - 1
                    ? AppColors.progress
                    : AppColors.textPrimary.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// La courbe des derniers relevés du processeur, de 0 à 100 %.
class _Sparkline extends StatelessWidget {
  const _Sparkline(this.values);

  final List<double> values;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: const Size(64, 28),
        painter: _SparklinePainter(List.of(values)),
      );
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter(this.values);

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (final (i, value) in values.indexed) {
      final x = size.width * i / (values.length - 1);
      final y = 1 + (size.height - 2) * (1 - value.clamp(0.0, 1.0));
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.progress
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) => old.values != values;
}
