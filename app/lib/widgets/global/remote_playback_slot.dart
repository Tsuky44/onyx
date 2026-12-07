import 'package:flutter/widgets.dart';

import '../../models/remote_playback.dart';

/// La place que la barre du haut garde à « Reprendre ici ».
///
/// La coquille possède la place, le bandeau de l'accueil la remplit (ce qui
/// se lit ailleurs, et de quoi le reprendre), et la barre la dessine
/// ([RemotePlaybackSlotScope]). Deux barres s'en servent :
///
/// - **un téléviseur** hors Apple TV (ADR-0136) : la notification de
///   l'accueil (`RemotePlaybackBanner`) est posée par-dessus le bandeau, sur
///   le chemin d'aucune rangée, et l'on ne savait pas y revenir une fois le
///   focus parti. Le bouton de la barre, lui, est au même niveau que les
///   onglets ;
/// - **un ordinateur** (ADR 2026-12-05) : la notification restait posée
///   au-dessus des rangées qui défilaient dessous. Au premier défilement, ou
///   au bout de quelques secondes, elle se range ([docked]) en une pastille
///   de la barre, qui la rouvre sous elle.
class RemotePlaybackSlot extends ChangeNotifier {
  RemotePlayback? _play;
  VoidCallback? _onResume;
  VoidCallback? _onDismiss;
  bool _docked = false;
  bool _disposed = false;

  /// Le focus du bouton de la barre d'un téléviseur : le bandeau l'y met
  /// quand la notification arrive, ou sur un appui court de lecture/pause.
  final FocusNode focus = FocusNode(debugLabel: 'Reprendre ici');

  /// Ce qui se lit sur un autre appareil ; nul quand il n'y a rien à
  /// reprendre, et le bouton disparaît.
  RemotePlayback? get play => _play;

  /// Reprend ici ; nul pendant que la reprise est déjà lancée.
  VoidCallback? get onResume => _onResume;

  /// Écarte cette lecture, depuis la carte que rouvre la pastille d'un
  /// ordinateur. Nul sur un téléviseur, où la notification ne s'écarte pas.
  VoidCallback? get onDismiss => _onDismiss;

  /// Sur un ordinateur, la notification de l'accueil s'est rangée dans la
  /// barre : la pastille n'existe que dans ce cas.
  bool get docked => _docked;

  void offer(
    RemotePlayback? play,
    VoidCallback? onResume, {
    VoidCallback? onDismiss,
    bool docked = false,
  }) {
    if (_disposed) return;
    final resume = play == null ? null : onResume;
    final dismiss = play == null ? null : onDismiss;
    final dock = play != null && docked;
    if (identical(play, _play) &&
        resume == _onResume &&
        dismiss == _onDismiss &&
        dock == _docked) {
      return;
    }
    _play = play;
    _onResume = resume;
    _onDismiss = dismiss;
    _docked = dock;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    focus.dispose();
    super.dispose();
  }
}

/// Rend la [RemotePlaybackSlot] de la coquille à ses descendants.
class RemotePlaybackSlotScope extends InheritedNotifier<RemotePlaybackSlot> {
  const RemotePlaybackSlotScope({
    super.key,
    required RemotePlaybackSlot slot,
    required super.child,
  }) : super(notifier: slot);

  /// La place, ou nul hors d'une coquille qui a une barre du haut (un
  /// téléviseur, une fenêtre large). Sans [listen], le widget n'est pas
  /// reconstruit à chaque changement.
  static RemotePlaybackSlot? maybeOf(BuildContext context,
      {bool listen = true}) {
    final scope = listen
        ? context.dependOnInheritedWidgetOfExactType<RemotePlaybackSlotScope>()
        : context.getInheritedWidgetOfExactType<RemotePlaybackSlotScope>();
    return scope?.notifier;
  }
}
