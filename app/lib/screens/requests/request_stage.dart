import '../../l10n/tr.dart';
import '../../models/my_request.dart';

/// Où en est une étape du parcours d'une demande.
enum RequestStepState {
  /// Franchie.
  done,

  /// En train de se faire (le téléchargement).
  active,

  /// On attend quelqu'un : la décision de qui modère.
  waiting,

  /// Pas encore atteinte.
  todo,
}

/// Une étape du parcours, avec le nom qu'elle porte dans cet état.
typedef RequestStep = ({String label, RequestStepState state});

/// Le parcours d'une demande, lu de son statut : demandée, approuvée,
/// téléchargée, disponible.
///
/// Le statut seul (« Approuvée ») ne disait pas ce qui restait à venir : la
/// carte montre les quatre étapes, et où la demande s'est arrêtée. Une
/// fonction pure, pour que le bandeau de l'onglet et la carte de « Mes
/// demandes » racontent la même chose.
abstract final class RequestTimeline {
  /// Les quatre étapes de [status]. Une demande refusée n'a pas de parcours :
  /// la carte dit son motif à la place.
  static List<RequestStep> steps(MyRequestStatus status) {
    final reached = _reached(status);
    RequestStepState at(int index) {
      if (index < reached) return RequestStepState.done;
      if (index > reached) return RequestStepState.todo;
      return switch (status) {
        MyRequestStatus.pending => RequestStepState.waiting,
        MyRequestStatus.processing ||
        MyRequestStatus.partial =>
          RequestStepState.active,
        MyRequestStatus.available => RequestStepState.done,
        _ => RequestStepState.todo,
      };
    }

    return [
      (label: tr('Demandé'), state: at(0)),
      (
        label: status == MyRequestStatus.pending
            ? tr('Approbation')
            : tr('Approuvé'),
        state: at(1),
      ),
      (label: tr('Téléchargement'), state: at(2)),
      (label: tr('Disponible'), state: at(3)),
    ];
  }

  /// L'étape où la demande se trouve, la première qui n'est pas franchie.
  static int _reached(MyRequestStatus status) => switch (status) {
        MyRequestStatus.pending => 1,
        MyRequestStatus.approved => 2,
        MyRequestStatus.processing || MyRequestStatus.partial => 2,
        MyRequestStatus.available => 3,
        MyRequestStatus.declined => 0,
      };

  /// La part du parcours déjà faite, de 0 à 1 : la progression chiffrée du
  /// téléchargement quand le compagnon la donne, sinon l'étape atteinte.
  static double fraction(MyRequest request) {
    final progress = request.progress;
    if (progress != null) return (progress / 100).clamp(0.0, 1.0);
    return switch (request.status) {
      MyRequestStatus.pending => 0.2,
      MyRequestStatus.approved => 0.4,
      MyRequestStatus.processing || MyRequestStatus.partial => 0.6,
      MyRequestStatus.available => 1,
      MyRequestStatus.declined => 0,
    };
  }

  /// Le statut en quelques mots, à droite du titre.
  static String shortLabel(MyRequest request) {
    final progress = request.progress;
    if (progress != null) return tr('{0} %', [progress.round()]);
    return switch (request.status) {
      MyRequestStatus.pending => tr('En attente'),
      MyRequestStatus.approved => tr('Approuvée'),
      MyRequestStatus.processing => tr('En cours'),
      MyRequestStatus.partial => tr('Partielle'),
      MyRequestStatus.available => tr('Disponible'),
      MyRequestStatus.declined => tr('Refusée'),
    };
  }

  /// Ce qui se passe, en une phrase : la raison d'attente du compagnon quand
  /// il en donne une, sinon celle du statut.
  static String sentence(MyRequest request) =>
      request.waitingMessage ??
      switch (request.status) {
        MyRequestStatus.pending => tr('En attente d’approbation'),
        MyRequestStatus.approved =>
          tr('Approuvée, le téléchargement va partir'),
        MyRequestStatus.processing => tr('Téléchargement en cours'),
        MyRequestStatus.partial => tr('Une partie est déjà disponible'),
        MyRequestStatus.available => tr('Disponible'),
        MyRequestStatus.declined => tr('Refusée'),
      };
}
