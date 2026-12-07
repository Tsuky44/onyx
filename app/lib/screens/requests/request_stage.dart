import '../../l10n/locale_formats.dart';
import '../../l10n/tr.dart';
import '../../models/my_request.dart';
import '../../models/request_transfer.dart';

/// Où en est une étape du parcours d'une demande.
enum RequestStepState {
  /// Franchie.
  done,

  /// En train de se faire : le téléchargement ou l'import avance.
  active,

  /// On attend quelqu'un ou quelque chose : la décision de qui modère, une
  /// release à télécharger, une place d'import.
  waiting,

  /// Rien ne bouge : en pause, sans source, import à relancer.
  stuck,

  /// Elle a échoué.
  failed,

  /// Pas encore atteinte, et c'est elle qu'on attend : aucune release n'est
  /// encore à télécharger. Le trait qui y mène s'arrête à mi-chemin, pour
  /// qu'on ne lise pas « téléchargement » là où rien ne se télécharge.
  awaited,

  /// Pas encore atteinte.
  todo,
}

/// Une étape du parcours, avec le nom qu'elle porte dans cet état.
typedef RequestStep = ({String label, RequestStepState state});

/// Le parcours d'une demande en quatre étapes : demandé, téléchargement,
/// import, disponible. Les mêmes qu'une release dans MediaHub et dans sorraa.
///
/// Le statut seul (« Approuvée ») ne disait pas ce qui restait à venir, et
/// « téléchargée » cachait l'import, qui peut durer autant. Quand le compagnon
/// dit où en est le titre ([MyRequest.transfer]), le parcours le suit à la
/// lettre ; sinon il se lit du statut. Des fonctions pures, pour que le
/// bandeau de l'onglet, la carte de « Mes demandes » et la fiche racontent la
/// même chose.
abstract final class RequestTimeline {
  /// Les quatre étapes de [status]. [transfer] dit, quand le compagnon le
  /// sait, si le titre en est au téléchargement ou à l'import, et comment
  /// va cette étape. Une demande refusée n'a pas de parcours : la carte dit
  /// son motif à la place.
  /// [waiting] : le compagnon dit pourquoi rien ne se télécharge encore. Le
  /// parcours s'arrête alors entre « Demandé » et « Téléchargement ».
  static List<RequestStep> steps(
    MyRequestStatus status, {
    RequestTransferSummary? transfer,
    bool waiting = false,
  }) {
    final (reached, state) = _place(status, transfer, waiting);
    return _steps(reached, state);
  }

  /// Les quatre étapes d'une demande : son statut, l'étape que le compagnon
  /// donne, et sa raison d'attente s'il en a une.
  static List<RequestStep> stepsOf(MyRequest request) => steps(
        journeyStatus(request),
        transfer: request.transfer,
        waiting: request.waitingMessage != null,
      );

  /// Le statut que le parcours dessine. C'est celui de la demande, sauf pour
  /// un lot dont il cache ce qui se passe : un lot prend le statut de sa
  /// saison la plus en retard, ou « partiel » dès qu'une saison est là.
  ///
  /// - Quelque chose avance (le compagnon donne son étape, ou un avancement
  ///   chiffré) : le parcours le suit, même si une autre saison attend encore.
  ///   Une demande dont rien n'est décidé reste à sa première étape : ce qui
  ///   avance est la demande d'un autre compte.
  /// - Rien n'avance et tout ce qui n'est pas là a été refusé : le parcours
  ///   est fini, il ne reste rien à attendre.
  static MyRequestStatus journeyStatus(MyRequest request) {
    final status = request.status;
    if (!request.isInFlight) return status;
    if (request.transfer != null || (request.progress ?? 0) > 0) {
      return status == MyRequestStatus.pending && !request.hasMixedSeasons
          ? status
          : MyRequestStatus.processing;
    }
    final nothingLeft = request.hasMixedSeasons &&
        request.seasonStatuses.every((season) =>
            season.status == MyRequestStatus.available ||
            season.status == MyRequestStatus.declined);
    return nothingLeft ? MyRequestStatus.available : status;
  }

  /// Les quatre étapes d'un titre demandé dont aucune release n'est encore à
  /// télécharger : « Demandé » franchi, le reste à venir.
  static List<RequestStep> waitingSteps() => _steps(1, RequestStepState.awaited);

  /// Les quatre étapes d'une release en route : « demandé » est franchi,
  /// son étape porte son état.
  static List<RequestStep> transferSteps(
          RequestTransferStep step, RequestTransferState state) =>
      _steps(_index(step), _stateOf(state));

  /// Les quatre étapes d'une release arrivée chez le gestionnaire : les trois
  /// premières sont franchies. La dernière porte [library] : franchie quand
  /// la bibliothèque d'Onyx détient le fichier, en cours tant qu'elle
  /// l'indexe, en attente si elle tarde.
  static List<RequestStep> finishedSteps(RequestStepState library) =>
      _steps(3, library);

  static List<RequestStep> _steps(int reached, RequestStepState state) {
    final names = [
      tr('Demandé'),
      tr('Téléchargement'),
      tr('Import'),
      tr('Disponible'),
    ];
    return [
      for (var i = 0; i < names.length; i++)
        (
          label: names[i],
          state: i < reached
              ? RequestStepState.done
              : i > reached
                  ? RequestStepState.todo
                  : state,
        ),
    ];
  }

  static int _index(RequestTransferStep step) =>
      step == RequestTransferStep.importing ? 2 : 1;

  static RequestStepState _stateOf(RequestTransferState state) =>
      switch (state) {
        RequestTransferState.active => RequestStepState.active,
        RequestTransferState.waiting => RequestStepState.waiting,
        RequestTransferState.stuck => RequestStepState.stuck,
        RequestTransferState.failed => RequestStepState.failed,
      };

  /// L'étape où la demande se trouve (la première qui n'est pas franchie) et
  /// son état. Une demande disponible les a toutes franchies.
  static (int, RequestStepState) _place(MyRequestStatus status,
      RequestTransferSummary? transfer, bool waiting) {
    switch (status) {
      case MyRequestStatus.declined:
        return (0, RequestStepState.todo);
      case MyRequestStatus.pending:
        return (0, RequestStepState.waiting);
      case MyRequestStatus.available:
        return (4, RequestStepState.done);
      case MyRequestStatus.approved:
      case MyRequestStatus.processing:
      case MyRequestStatus.partial:
        if (transfer != null) {
          return (_index(transfer.step), _stateOf(transfer.state));
        }
        // Approuvée, partielle ou en attente d'une release : partie chez le
        // gestionnaire, qui n'a rien à télécharger. « Partielle » dit ce qui
        // est là, pas que le reste arrive : One Piece montrait un
        // téléchargement à 0 % quand rien ne se téléchargeait.
        return (
          1,
          waiting || status != MyRequestStatus.processing
              ? RequestStepState.awaited
              : RequestStepState.active,
        );
    }
  }

  /// L'avancement que le compagnon donne, de 0 à 100 : celui de l'étape en
  /// cours, sinon la progression chiffrée du téléchargement. Null quand rien
  /// n'est chiffré.
  ///
  /// Zéro sans étape ne chiffre un téléchargement que si la demande en est
  /// là. Pour une demande approuvée ou partielle, c'est l'absence de
  /// téléchargement, et la carte en dessinait une barre « 0 % » nue.
  static double? _measured(MyRequest request) {
    final transfer = request.transfer;
    if (transfer != null) return transfer.progress;
    final progress = request.progress;
    if (progress == null) return null;
    if (progress <= 0 && request.status != MyRequestStatus.processing) {
      return null;
    }
    return progress;
  }

  /// L'avancement de l'étape en cours, de 0 à 1, ou null : celui que le
  /// compagnon donne pour le téléchargement ou l'import.
  static double? stepProgress(MyRequest request) {
    final measured = _measured(request);
    return measured == null ? null : (measured / 100).clamp(0.0, 1.0);
  }

  /// Le même avancement en pour cent entiers, arrondi une seule fois : la
  /// carte et le bandeau disent le même nombre.
  static int? stepPercent(MyRequest request) =>
      _measured(request)?.clamp(0, 100).round();

  /// La part du parcours déjà faite, de 0 à 1, pour ranger les demandes de
  /// la plus avancée à la moins avancée : le téléchargement pèse 40 % du
  /// chemin, l'import 30 %.
  static double fraction(MyRequest request) {
    final share = stepProgress(request) ?? 0.5;
    switch (request.status) {
      case MyRequestStatus.declined:
        return 0;
      case MyRequestStatus.pending:
        return 0.1;
      case MyRequestStatus.available:
        return 1;
      case MyRequestStatus.approved:
      case MyRequestStatus.processing:
      case MyRequestStatus.partial:
        final transfer = request.transfer;
        if (transfer?.step == RequestTransferStep.importing) {
          return 0.65 + 0.3 * share;
        }
        // Rien ne se télécharge : elle passe après celles qui avancent.
        if (transfer == null &&
            stepProgress(request) == null &&
            request.status != MyRequestStatus.processing) {
          return 0.25;
        }
        return 0.25 + 0.4 * share;
    }
  }

  /// Le jour de sortie d'un film ou d'une saison demandés et pas encore
  /// sortis, aujourd'hui compris, ou null ([MyRequest.releaseDate]). Rien ne
  /// l'attend plus dès qu'une release est en route.
  static DateTime? upcomingRelease(MyRequest request, [DateTime? now]) {
    final release = request.releaseDate;
    if (release == null ||
        !request.isInFlight ||
        request.transfer != null ||
        stepProgress(request) != null) {
      return null;
    }
    // Le jour tel que MediaHub l'écrit (minuit UTC), sans fuseau : la sortie
    // du 1er décembre reste le 1er décembre à Paris comme à Montréal.
    final day = DateTime(release.year, release.month, release.day);
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    return day.isBefore(today) ? null : day;
  }

  /// Le statut en quelques mots, à droite du titre.
  static String shortLabel(MyRequest request) {
    final transfer = request.transfer;
    final percent = stepPercent(request);
    if (transfer != null) {
      return switch (transfer.state) {
        RequestTransferState.active => tr('{0} %', [percent]),
        RequestTransferState.waiting => tr('En attente'),
        RequestTransferState.stuck => tr('Bloqué'),
        RequestTransferState.failed => tr('Échec'),
      };
    }
    if (percent != null) return tr('{0} %', [percent]);
    // La date seulement quand la phrase dessous ne la dit pas déjà.
    final release = upcomingRelease(request);
    if (release != null && !request.releaseInReason) {
      return tr('Sortie le {0}', [LocaleFormats.shortDate(release)]);
    }
    return switch (request.status) {
      MyRequestStatus.pending => tr('En attente'),
      // « Approuvée » au-dessus de « Release non disponible » se contredisait.
      MyRequestStatus.approved when request.waitingMessage != null =>
        tr('En attente'),
      MyRequestStatus.approved => tr('Approuvée'),
      MyRequestStatus.processing => tr('En cours'),
      MyRequestStatus.partial => tr('Partielle'),
      MyRequestStatus.available => tr('Disponible'),
      MyRequestStatus.declined => tr('Refusée'),
    };
  }

  /// Ce qui se passe, en une phrase : la raison d'attente quand il y en a
  /// une, sinon l'étape en cours, sinon celle du statut.
  static String sentence(MyRequest request) {
    // La raison passe devant : le serveur l'a précisée (« Au cinéma depuis le
    // …, sortie numérique le … ») et l'étiquette garde la date à côté. Sans
    // raison, une date à venir dit ce qui suivra.
    final waiting = request.waitingMessage;
    if (waiting != null) return waiting;
    if (upcomingRelease(request) != null) {
      return tr('Le téléchargement partira à sa sortie.');
    }
    final transfer = request.transfer;
    if (transfer != null && request.isInFlight) {
      return _transferSentence(transfer);
    }
    return switch (journeyStatus(request)) {
      MyRequestStatus.pending => tr('En attente d’approbation'),
      MyRequestStatus.approved => tr('Approuvée, le téléchargement va partir'),
      MyRequestStatus.processing => tr('Téléchargement en cours'),
      MyRequestStatus.partial => tr('Une partie est là, le reste attend'),
      // Un lot dont le reste a été refusé : plus rien n'arrivera.
      MyRequestStatus.available => request.isInFlight
          ? tr('Une partie est déjà disponible')
          : tr('Disponible'),
      MyRequestStatus.declined => tr('Refusée'),
    };
  }

  static String _transferSentence(RequestTransferSummary transfer) {
    if (transfer.step == RequestTransferStep.importing) {
      return switch (transfer.state) {
        RequestTransferState.active => tr('Import dans la bibliothèque'),
        RequestTransferState.waiting => tr('Téléchargé, en attente d’import'),
        RequestTransferState.stuck => tr('Import bloqué'),
        RequestTransferState.failed => tr('Import échoué'),
      };
    }
    return switch (transfer.state) {
      RequestTransferState.active => transfer.count > 1
          ? tr('{0} téléchargements en cours', [transfer.count])
          : tr('Téléchargement en cours'),
      RequestTransferState.waiting => tr('En file d’attente chez le client'),
      RequestTransferState.stuck => tr('Téléchargement bloqué'),
      RequestTransferState.failed => tr('Téléchargement échoué'),
    };
  }
}
