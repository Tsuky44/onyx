import 'dart:math' as math;

import '../../../models/server_activity.dart';

/// Une tranche de dernière activité, de la plus récente à la plus ancienne.
enum TimelineBand { now, today, week, month, older }

/// Une tranche posée sur la frise.
class BandSlot {
  const BandSlot(this.band, this.left, this.width, this.devices);
  final TimelineBand band;
  final double left;
  final double width;
  final List<ConnectedDevice> devices;
}

/// Un appareil posé sur la frise : son centre, et le bas de sa pastille depuis
/// le bas de la frise.
class DeviceDot {
  const DeviceDot(this.device, this.center, this.bottom);
  final ConnectedDevice device;
  final double center;
  final double bottom;
}

/// La frise calculée : chaque appareil à l'endroit de sa dernière activité, et
/// empilé sur les autres quand ils se touchent.
class TimelineLayout {
  const TimelineLayout._(this.bands, this.dots, this.dotSize);

  final List<BandSlot> bands;
  final List<DeviceDot> dots;
  final double dotSize;

  /// Une session sans activité pendant 90 jours est fermée par le serveur.
  static const int _lastDay = 90;
  static const double _floor = 8;

  /// La plus petite pastille : au-delà, des appareils se recouvrent en haut.
  static const double _smallestDot = 8;

  static TimelineBand bandOf(ConnectedDevice device, DateTime now) {
    if (device.isCurrent) return TimelineBand.now;
    final age = now.difference(device.lastSeenAt);
    if (age.inMinutes < 5) return TimelineBand.now;
    if (!device.lastSeenAt.toLocal().isBefore(_midnight(now))) {
      return TimelineBand.today;
    }
    if (age.inDays < 7) return TimelineBand.week;
    if (age.inDays < ConnectedDevice.idleDays) return TimelineBand.month;
    return TimelineBand.older;
  }

  static DateTime _midnight(DateTime now) =>
      DateTime(now.year, now.month, now.day);

  /// [compact] range les pastilles en grille au lieu de les poser à leur date :
  /// sur un téléphone, une tranche n'a la place que de quelques colonnes.
  static TimelineLayout of(
    List<ConnectedDevice> devices, {
    required double width,
    required double height,
    required double dot,
    required DateTime now,
    bool compact = false,
  }) {
    final weights = compact
        ? const [1.0, 1.2, 1.5, 2.5, 3.1]
        : const [1.2, 1.3, 2.0, 2.6, 3.2];
    final total = weights.fold<double>(0, (sum, weight) => sum + weight);
    final sorted = [...devices]
      ..sort((a, b) => b.lastSeenAt.compareTo(a.lastSeenAt));
    var left = 0.0;
    final bands = [
      for (final band in TimelineBand.values)
        () {
          final own = width * weights[band.index] / total;
          final slot = BandSlot(band, left, own, [
            for (final device in sorted)
              if (bandOf(device, now) == band) device,
          ]);
          left += own;
          return slot;
        }(),
    ];

    // Toutes de la même taille : réduites ensemble jusqu'à ce que la tranche la
    // plus chargée tienne.
    var size = dot;
    while (true) {
      final smallest = size <= _smallestDot;
      final dots = <DeviceDot>[];
      var fits = true;
      for (final band in bands) {
        final placed = (compact ? null : _byDate(band, size, height, now)) ??
            _grid(band, size, height, overlap: smallest);
        if (placed == null) {
          fits = false;
          break;
        }
        dots.addAll(placed);
      }
      if (fits) return TimelineLayout._(bands, dots, size);
      size = math.max(_smallestDot, size - 2);
    }
  }

  static int _rows(double size, double height) =>
      math.max(1, ((height - _floor) / (size + 3)).floor());

  /// Nul quand une pile dépasserait la frise.
  static List<DeviceDot>? _byDate(
      BandSlot band, double size, double height, DateTime now) {
    final rows = _rows(size, height);
    final margin = size / 2 + 4;
    final room = math.max(0.0, band.width - 2 * margin);
    final out = <DeviceDot>[];
    final levels = <List<double>>[];
    for (final device in band.devices) {
      final center =
          band.left + margin + _progress(band.band, device, now) * room;
      var row = 0;
      while (row < levels.length &&
          levels[row].any((taken) => (taken - center).abs() < size + 2)) {
        row++;
      }
      if (row >= rows) return null;
      if (row == levels.length) levels.add([]);
      levels[row].add(center);
      out.add(DeviceDot(device, center, _floor + row * (size + 3)));
    }
    return out;
  }

  static List<DeviceDot>? _grid(BandSlot band, double size, double height,
      {required bool overlap}) {
    final step = size + 2;
    final columns = math.max(1, ((band.width - 6) / step).floor());
    final rows = _rows(size, height);
    if (!overlap && band.devices.length > columns * rows) return null;
    final used = math.min(columns, math.max(1, band.devices.length));
    final start = band.left + (band.width - used * step) / 2;
    return [
      for (final (i, device) in band.devices.indexed)
        DeviceDot(
          device,
          start + (i % columns + .5) * step,
          _floor + math.min(i ~/ columns, rows - 1) * (size + 3),
        ),
    ];
  }

  /// Où l'appareil se pose dans sa tranche, de 0 (récent) à 1 (ancien).
  static double _progress(
      TimelineBand band, ConnectedDevice device, DateTime now) {
    final midnight = now.difference(_midnight(now)).inMinutes.toDouble();
    const day = 24 * 60.0;
    final (from, to) = switch (band) {
      TimelineBand.now => (0.0, 0.0),
      TimelineBand.today => (5.0, midnight),
      TimelineBand.week => (midnight, 7 * day),
      TimelineBand.month => (7 * day, ConnectedDevice.idleDays * day),
      TimelineBand.older => (ConnectedDevice.idleDays * day, _lastDay * day),
    };
    if (to <= from) return .5;
    final age = now.difference(device.lastSeenAt).inMinutes;
    return ((age - from) / (to - from)).clamp(0.0, 1.0);
  }

  /// Les appareils dont la pastille est entre [from] et [to].
  List<ConnectedDevice> between(double from, double to) => [
        for (final dot in dots)
          if (dot.center >= from && dot.center <= to) dot.device,
      ];
}
