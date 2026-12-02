import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:onyx_mpv_macos/onyx_mpv_macos.dart';

import '../../../utils/app_platform.dart';
import '../../../utils/mpv_native_view.dart';
import '../player_engine.dart';
import 'mpv_subtitle_overlay.dart';
import 'mpv_window_host.dart';
import 'native_video_framing.dart';

/// Le cadrage demandé par l'écran, traduit en options mpv.
///
/// mpv dessine lui-même dans sa vue : c'est donc lui qui fait le letterbox ou
/// le recadrage, pas Flutter, qui ne voit qu'une vue native.
///
/// Le cadre se place comme partout ailleurs, par
/// [NativeVideoFraming.frameRect], puis se dit à mpv en zoom et en décalage à
/// partir de l'image entière, qu'il pose de lui-même : `video-zoom` en log₂,
/// `video-pan-*` en fractions de l'image agrandie. C'est ce qui lui fait
/// retirer des bandes incrustées hors du centre, ce que `panscan` ne sait pas
/// (ADR-0067). Sans rapport ni place connus, seul `cover` rogne, par
/// `panscan` : mpv, lui, connaît l'image et remplit juste.
abstract final class MpvFraming {
  static Map<String, String> properties(
    BoxFit fit,
    double? aspectRatio, {
    Size box = Size.zero,
    Rect? activeArea,
    // La part de [box] que la fenêtre de mpv couvre, quand elle ne la couvre
    // pas toute : l'image garde sa place dans [box], et c'est la fenêtre qui en
    // montre moins. mpv cadrant dans sa fenêtre, tout s'y rapporte à elle.
    Rect? window,
  }) {
    final aspectOverride =
        aspectRatio != null && aspectRatio > 0 ? '$aspectRatio' : 'no';
    if (fit == BoxFit.fill) {
      return _options('no', '0.0', aspectOverride);
    }
    if (aspectRatio == null || aspectRatio <= 0 || box.isEmpty) {
      return _options('yes', fit == BoxFit.cover ? '1.0' : '0.0', aspectOverride);
    }
    final rect = NativeVideoFraming.frameRect(
      fit,
      aspectRatio,
      box,
      activeArea: activeArea,
    );
    final view =
        window == null || window.isEmpty ? Offset.zero & box : window;
    final whole =
        NativeVideoFraming.framedSize(BoxFit.contain, aspectRatio, view.size);
    return _options(
      'yes',
      '0.0',
      aspectOverride,
      zoom: math.log(rect.width / whole.width) / math.ln2,
      panX: (rect.center.dx - view.center.dx) / rect.width,
      panY: (rect.center.dy - view.center.dy) / rect.height,
    );
  }

  static Map<String, String> _options(
    String keepAspect,
    String panscan,
    String aspectOverride, {
    double zoom = 0,
    double panX = 0,
    double panY = 0,
  }) {
    // Arrondi : l'écran se reconstruit à chaque seconde, et une option qui
    // change dans sa sixième décimale serait renvoyée à mpv à chaque fois.
    String fixed(double value) {
      final text = value.toStringAsFixed(4);
      return text == '-0.0000' ? '0.0000' : text;
    }

    return {
      'keepaspect': keepAspect,
      'panscan': panscan,
      'video-aspect-override': aspectOverride,
      'video-zoom': fixed(zoom),
      'video-pan-x': fixed(panX),
      'video-pan-y': fixed(panY),
    };
  }
}

/// Ce que la sortie native (gpu-next dans une vue AppKit) demande en plus.
///
/// Passe par [MpvNativeOutput] et non par les options du lecteur : ce sont
/// celles de la sortie vidéo, appliquées hors du thread de l'interface.
Future<void> applyMpvNativeOutputTuning(PlayerEngine engine) async {
  if (!MpvNativeView.enabled) return;
  final output = await engine.nativeOutput;
  final properties = {
    // Laisse gpu-next passer l'écran en HDR (EDR) quand la source l'est.
    'target-colorspace-hint': 'yes',
    // Les touches média appartiennent au NowPlayingController de l'app.
    'input-media-keys': 'no',
    // Chaque image calée sur le son : le mode par défaut de mpv, dit
    // explicitement pour qu'aucun réglage de la texture ne s'y substitue.
    'video-sync': 'audio',
  };
  for (final entry in properties.entries) {
    try {
      await output.setProperty(entry.key, entry.value);
    } catch (e) {
      debugPrint('mpv: option ${entry.key}=${entry.value} refusée: $e');
    }
  }
}

/// La surface de mpv quand il dessine dans une vue native ([MpvHostView]),
/// avec les sous-titres texte par-dessus.
class MpvNativeSurface extends StatefulWidget {
  const MpvNativeSurface({
    super.key,
    required this.engine,
    required this.fit,
    required this.subtitleKey,
    this.aspectRatio,
    this.activeArea,
  });

  final PlayerEngine engine;
  final BoxFit fit;
  final double? aspectRatio;
  final Rect? activeArea;
  final GlobalKey<MpvSubtitleOverlayState> subtitleKey;

  @override
  State<MpvNativeSurface> createState() => _MpvNativeSurfaceState();
}

class _MpvNativeSurfaceState extends State<MpvNativeSurface> {
  /// Les options déjà portées à mpv : l'écran se reconstruit à chaque seconde,
  /// mpv n'est appelé que quand le cadrage change vraiment.
  Map<String, String>? _applied;

  Size _box = Size.zero;

  /// La part de la surface que la fenêtre de mpv couvre (Windows), ou nul :
  /// toute la surface.
  Rect? _visible;

  /// Les envois se suivent : pendant que l'image se range dans la vignette, il
  /// en part un toutes les 16 ms, et deux qui se croiseraient laisseraient à
  /// mpv le zoom de l'un et le décalage de l'autre.
  Future<void> _sending = Future<void>.value();

  void _handleVisible(Rect? visible) {
    _visible = visible;
    _syncFraming(_box);
  }

  /// Recalculé à chaque mise en page : « Remplir la hauteur » rogne ou non
  /// selon la forme de la fenêtre, qu'on peut retailler en cours de film.
  void _syncFraming(Size box) {
    _box = box;
    final properties = MpvFraming.properties(
      widget.fit,
      widget.aspectRatio,
      box: box,
      activeArea: widget.activeArea,
      window: _visible,
    );
    if (mapEquals(properties, _applied)) return;
    _applied = properties;
    final engine = widget.engine;
    _sending = _sending.then((_) async {
      // Un cadrage plus récent attend derrière : celui-ci ne se verrait pas.
      if (!identical(_applied, properties)) return;
      final output = await engine.nativeOutput;
      for (final entry in properties.entries) {
        await output.setProperty(entry.key, entry.value);
      }
    }).catchError((Object error) {
      debugPrint('mpv: cadrage refusé: $error');
      // Réessayé à la mise en page suivante plutôt que tenu pour appliqué.
      _applied = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.engine;
    return LayoutBuilder(builder: (context, constraints) {
      _syncFraming(constraints.biggest);
      return _surface(engine);
    });
  }

  Widget _surface(PlayerEngine engine) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (AppPlatform.isWindows)
          // Pas de vue native sous Windows : une fenêtre mpv sous celle de
          // l'app, vue à travers un trou (ADR-0061).
          MpvWindowHost(
            onVisible: _handleVisible,
            setProperty: (name, value) async {
              final output = await engine.nativeOutput;
              await output.setProperty(name, value);
            },
          )
        else
          MpvHostView(
            onAttach: (view) async {
              final output = await engine.nativeOutput;
              await output.attach(view);
            },
            onDetach: (view) async {
              final output = await engine.nativeOutput;
              await output.detach(view);
            },
          ),
        MpvSubtitleOverlay(key: widget.subtitleKey, player: engine.player),
      ],
    );
  }
}
