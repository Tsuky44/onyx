/// Une lecture qui se dit en cours, sans tampon, et dont l'horloge ne bouge
/// plus.
///
/// Vu sur un Galaxy S21 en séance partagée (2026-11-29) : après une coupure
/// réseau rattrapée, ExoPlayer est resté treize minutes « en lecture » sur une
/// image fixe, sans son, sans tampon ni erreur. Rien ne le voyait :
/// [PlaybackRescue] ne jugeait qu'un moteur qui se dit en tampon, et la séance
/// n'attend qu'un appareil qui charge. Les recalages de la séance, eux, la
/// faisaient sauter toutes les deux secondes vers la position des autres : une
/// horloge qui « avance » par bonds sans jamais défiler.
///
/// La règle : un relevé par seconde. Tant que la lecture doit avancer
/// ([observe] `shouldAdvance`), une position restée à moins de [minAdvanceMs]
/// de son point d'ancrage pendant [samplesBeforeFrozen] relevés est figée. Un
/// bond annoncé ([expectJumpTo]) déplace l'ancrage sans remettre le compte à
/// zéro : une recherche n'est pas une lecture qui défile.
///
/// L'image aussi doit avancer. Revu sur le même Galaxy S21 (2026-12-06) :
/// la position défilait, sans image ni son, et la règle ci-dessus n'y voyait
/// qu'une lecture saine. Quand le moteur compte les images rendues en direct
/// (`frames`), une horloge qui avance sans qu'aucune nouvelle image ne
/// s'affiche reste donc immobile pour ce compte.
class FrozenClock {
  FrozenClock({
    this.samplesBeforeFrozen = 6,
    this.minAdvanceMs = 300,
    this.jumpToleranceMs = 1500,
    this.jumpWindow = 3,
  });

  /// Combien de relevés immobiles d'affilée font une lecture figée. Une
  /// recherche saine se pose en une à trois secondes, sous tampon (donc hors
  /// compte) ; six secondes d'image fixe sans tampon n'ont rien de normal.
  final int samplesBeforeFrozen;

  /// Ce que la position doit avoir parcouru depuis l'ancrage pour que la
  /// lecture défile. Assez bas pour une vitesse ralentie de 8 % (séance).
  final int minAdvanceMs;

  /// L'écart à la cible d'un bond annoncé sous lequel la nouvelle position est
  /// ce bond, et pas un défilement. Large : la cible arrive en secondes.
  final int jumpToleranceMs;

  /// Combien de relevés un bond annoncé reste attendu. Le moteur rapporte la
  /// position visée tout de suite ou presque.
  final int jumpWindow;

  int? _anchorMs;
  int? _anchorFrames;
  int _still = 0;
  bool _frozen = false;
  int? _jumpTargetMs;
  int _jumpWait = 0;

  /// Figée depuis le relevé qui l'a dit, jusqu'à ce qu'elle défile de nouveau
  /// ou cesse de devoir avancer.
  bool get frozen => _frozen;

  /// Le gel en cours est celui d'une image arrêtée sous une horloge qui
  /// avance, et non d'une horloge arrêtée. Pour le journal.
  bool get clockRunning => _clockRunning;
  bool _clockRunning = false;

  /// Une recherche part vers [targetMs] : le bond qui suivra n'est pas un
  /// défilement.
  void expectJumpTo(int targetMs) {
    _jumpTargetMs = targetMs;
    _jumpWait = jumpWindow;
  }

  /// Un relevé. Vrai au seul relevé où la lecture devient figée.
  ///
  /// [frames] : les images rendues à l'instant, quand le moteur les compte en
  /// direct ; null sinon, et la position juge seule.
  bool observe({
    required bool shouldAdvance,
    required int positionMs,
    int? frames,
  }) {
    if (!shouldAdvance) {
      reset();
      return false;
    }
    final anchor = _anchorMs;
    if (anchor == null) {
      _anchorMs = positionMs;
      _anchorFrames = frames;
      return false;
    }
    // Un compte absent, ou qui repart de zéro (le rendu s'est réinitialisé) :
    // pas de quoi juger l'image à ce relevé, seulement de quoi ré-ancrer.
    final anchorFrames = _anchorFrames;
    final bool pictureMoved;
    if (frames != null && anchorFrames != null && frames >= anchorFrames) {
      pictureMoved = frames > anchorFrames;
    } else {
      _anchorFrames = frames;
      pictureMoved = true;
    }
    final clockMoved = (positionMs - anchor).abs() >= minAdvanceMs;
    if (_absorbJump(positionMs)) {
      _anchorMs = positionMs;
    } else if (clockMoved && pictureMoved) {
      _anchorMs = positionMs;
      _anchorFrames = frames;
      _still = 0;
      _frozen = false;
      return false;
    }
    _still++;
    if (_frozen || _still < samplesBeforeFrozen) return false;
    _frozen = true;
    _clockRunning = clockMoved;
    return true;
  }

  /// Le bond annoncé est arrivé : la position est sur sa cible.
  bool _absorbJump(int positionMs) {
    final target = _jumpTargetMs;
    if (target == null) return false;
    if ((positionMs - target).abs() <= jumpToleranceMs) {
      _jumpTargetMs = null;
      return true;
    }
    if (--_jumpWait <= 0) _jumpTargetMs = null;
    return false;
  }

  void reset() {
    _anchorMs = null;
    _anchorFrames = null;
    _clockRunning = false;
    _still = 0;
    _frozen = false;
    _jumpTargetMs = null;
  }
}
