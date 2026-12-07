import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../theme/app_type.dart';
import '../../../../utils/format.dart';

/// Une ligne de la carte du serveur qui se mesure en part d'un tout : le
/// processeur, un disque. Le libellé et la valeur comme [AdminInfoRow], et une
/// barre dessous qui passe à l'orange puis au rouge quand la machine sature.
class ServerMeterRow extends StatelessWidget {
  const ServerMeterRow({
    super.key,
    required this.label,
    required this.value,
    required this.fraction,
  });

  /// Le processeur de la machine entière, pas seulement celui d'Onyx : un
  /// transcodage lent se comprend aussi par ce qui tourne à côté.
  factory ServerMeterRow.cpu(double usage) => ServerMeterRow(
        label: tr('Processeur'),
        value: '${(usage * 100).round()} %',
        fraction: usage,
      );

  /// Un disque, nommé par ce qu'Onyx y range : c'est ce qu'on connaît, pas
  /// son point de montage.
  factory ServerMeterRow.disk(ServerDisk disk) {
    final names = [
      ...disk.libraries,
      if (disk.holdsData) tr('données d’Onyx'),
    ];
    return ServerMeterRow(
      label:
          names.isEmpty ? tr('Disque') : tr('Disque · {0}', [names.join(', ')]),
      value: tr('{0} libres sur {1}',
          [formatBytes(disk.freeBytes), formatBytes(disk.totalBytes)]),
      fraction: disk.usedFraction,
    );
  }

  final String label;
  final String value;

  /// La part occupée, entre 0 et 1.
  final double fraction;

  /// Au-delà, la barre prévient ; au-delà de la seconde, elle alarme. Un
  /// disque plein à 90 % laisse encore quelques films, un transcodage n'a
  /// plus où écrire ses segments bien avant 100 %.
  static const _warnFrom = 0.75;
  static const _alarmFrom = 0.9;

  Color get _color => fraction >= _alarmFrom
      ? AppColors.error
      : fraction >= _warnFrom
          ? AppColors.warning
          : AppColors.progress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      value: value,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.subhead),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: fraction.clamp(0.0, 1.0)),
                  duration: AppMotion.move(context, AppMotion.emphasis),
                  curve: AppMotion.curve,
                  builder: (_, v, __) => LinearProgressIndicator(
                    value: v,
                    minHeight: 4,
                    backgroundColor: AppColors.surfaceHover,
                    color: _color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
