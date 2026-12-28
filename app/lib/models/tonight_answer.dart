import 'tonight_idea.dart';

/// Qui a coupé les idées pour ce soir (ADR
/// 2026-12-28-fytroz-couper-les-idees-du-soir).
enum TonightOff {
  /// Pour tous les comptes, dans Administration > Serveur.
  server,

  /// Un administrateur, pour ce compte : lui seul les remet.
  admin,

  /// Le compte lui-même.
  self;

  /// Nul quand les idées sont là, ou pour un serveur qui ne sait pas les couper.
  static TonightOff? parse(Object? raw) =>
      values.where((off) => off.name == raw).firstOrNull;
}

/// La réponse de `GET /api/tonight` : les idées, ou qui les a coupées.
class TonightAnswer {
  const TonightAnswer({
    this.ideas = const [],
    this.off,
    this.canTurnOff = false,
  });

  final List<TonightIdea> ideas;
  final TonightOff? off;

  /// Le serveur sait les couper : il le dit en envoyant `off`.
  final bool canTurnOff;

  factory TonightAnswer.fromJson(Map<String, dynamic> json) => TonightAnswer(
        ideas: TonightIdea.listFromResponse(json),
        off: TonightOff.parse(json['off']),
        canTurnOff: json.containsKey('off'),
      );
}
