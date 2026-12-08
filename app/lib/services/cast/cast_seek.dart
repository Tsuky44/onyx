/// Où aller quand la télécommande demande une seconde du film.
///
/// Une session HLS du serveur commence à [sessionStart] secondes du fichier et
/// grandit au fil du transcodage (playlist `event`) : le récepteur ne peut
/// reculer que jusqu'à son début, et n'avancer qu'un peu au-delà de ce qu'il
/// lit, là où le serveur a déjà écrit. Plus loin, il faut une session neuve qui
/// commence à l'endroit voulu.
sealed class CastSeekPlan {
  const CastSeekPlan();

  /// [target] en secondes du fichier, [sessionStart] et [playing] aussi.
  factory CastSeekPlan.of({
    required int target,
    required int sessionStart,
    required int playing,
  }) {
    if (target >= sessionStart && target <= playing + aheadInSession) {
      return CastSeekWithin(target - sessionStart);
    }
    return CastSeekReopen(target);
  }

  /// Ce qu'un saut en avant peut franchir dans la session en cours. Le
  /// serveur garde au moins 32 s écrites et visibles au-delà du dernier
  /// segment demandé (`segmentsAhead`, `server/streaming`) ; ce qu'il a de
  /// plus ne se lit nulle part côté téléphone. 30 s couvrent les sauts de
  /// ±10 s sans parier sur le reste.
  static const int aheadInSession = 30;
}

/// Un saut dans la session en cours, à [offset] secondes de son début.
final class CastSeekWithin extends CastSeekPlan {
  const CastSeekWithin(this.offset);
  final int offset;
}

/// Une session neuve, qui commence à [start] secondes du fichier.
final class CastSeekReopen extends CastSeekPlan {
  const CastSeekReopen(this.start);
  final int start;
}
