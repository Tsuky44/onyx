import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'pinch_zoom_fit.dart';

/// Un pincement fait sur le pavé tactile d'un ordinateur portable.
///
/// Le pavé n'envoie pas deux doigts, contrairement à un écran tactile : le
/// système a déjà lu le geste et n'en donne que l'échelle. [PinchTracker], qui
/// mesure l'écart entre deux pointeurs, n'y verrait donc rien. Deux formes
/// arrivent :
///
/// - une application Windows ou macOS reçoit un geste avec un début et une fin,
///   dont l'échelle est comptée depuis le début ([start], [update]) ;
/// - un navigateur n'a qu'une rafale de petits facteurs, sans début ni fin
///   ([signal]) : c'est un silence qui sépare deux gestes.
///
/// Les seuils sont ceux des doigts ([PinchZoomFit]), et un geste ne décide
/// qu'une fois, pour la même raison.
class TrackpadPinch {
  /// Le silence après lequel un facteur de plus ouvre un nouveau geste. Une
  /// rafale en envoie un par image, soit toutes les 16 ms environ.
  static const Duration burstGap = Duration(milliseconds: 250);

  bool _resolved = false;

  double _burstScale = 1;
  Duration? _lastSignalAt;

  void start() => _resolved = false;

  PinchZoom? update(double scale) {
    if (_resolved) return null;
    // Le système ne parle d'échelle que pour deux doigts : un défilement
    // arrive avec une échelle de 1, qui ne décide rien.
    final zoom = PinchZoomFit.resolve(scale: scale, pointerCount: 2);
    if (zoom != null) _resolved = true;
    return zoom;
  }

  PinchZoom? signal(PointerScaleEvent event) {
    final last = _lastSignalAt;
    if (last == null || event.timeStamp - last > burstGap) {
      _burstScale = 1;
      start();
    }
    _lastSignalAt = event.timeStamp;
    _burstScale *= event.scale;
    return update(_burstScale);
  }
}

/// Écoute le pincement du pavé tactile au-dessus de [child], sans rien prendre
/// aux clics ni à la molette.
class TrackpadPinchListener extends StatefulWidget {
  const TrackpadPinchListener({
    super.key,
    required this.onPinchZoom,
    required this.child,
  });

  final ValueChanged<PinchZoom> onPinchZoom;
  final Widget child;

  @override
  State<TrackpadPinchListener> createState() => _TrackpadPinchListenerState();
}

class _TrackpadPinchListenerState extends State<TrackpadPinchListener> {
  final TrackpadPinch _pinch = TrackpadPinch();

  void _report(PinchZoom? zoom) {
    if (zoom != null) widget.onPinchZoom(zoom);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerPanZoomStart: (_) => _pinch.start(),
      onPointerPanZoomUpdate: (event) => _report(_pinch.update(event.scale)),
      onPointerSignal: (event) {
        if (event is PointerScaleEvent) _report(_pinch.signal(event));
      },
      child: widget.child,
    );
  }
}
