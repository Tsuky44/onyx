/// Une release en route chez MediaHub, rangée sur le parcours à quatre étapes
/// d'une demande : demandé, téléchargement, import, disponible.
///
/// MediaHub lit sorraa et décide de l'étape et de son état ; le serveur d'Onyx
/// relaie (`transfers` de `GET /api/requests/progress`, `transfer` d'une
/// demande) ; l'app dessine. Les nombres arrivent bruts (octets, secondes) :
/// c'est ici, dans la langue de l'app, qu'ils prennent leur forme.
library;

/// L'étape du parcours où en est une release ou un titre. « Demandé » est
/// déjà franchi ; « disponible » la sort de la liste.
enum RequestTransferStep { downloading, importing }

/// Comment va l'étape en cours.
enum RequestTransferState {
  /// Elle avance.
  active,

  /// Elle attend son tour : la file du client, une place d'import.
  waiting,

  /// Rien ne bouge : en pause, sans source, import à relancer.
  stuck,

  /// Elle a échoué.
  failed,
}

RequestTransferStep _stepFrom(Object? raw) => raw == 'import'
    ? RequestTransferStep.importing
    : RequestTransferStep.downloading;

// Un état que cette version ne connaît pas se lit « en cours » : le parcours
// reste dessiné, sans alerte inventée.
RequestTransferState _stateFrom(Object? raw) =>
    RequestTransferState.values.firstWhere((state) => state.name == raw,
        orElse: () => RequestTransferState.active);

/// Le suivi d'un titre résumé en une étape, pour une carte de « Mes
/// demandes » : l'étape en cours, son état, son avancement.
class RequestTransferSummary {
  const RequestTransferSummary({
    required this.step,
    required this.state,
    required this.progress,
    this.count = 1,
  });

  final RequestTransferStep step;
  final RequestTransferState state;

  /// De 0 à 100 : l'avancement de l'étape en cours.
  final double progress;

  /// Combien de releases sont en route pour le titre.
  final int count;

  /// Null quand le compagnon ne donne pas de suivi (Radarr, Sonarr, Seerr,
  /// OnyxHub, ou rien en route).
  static RequestTransferSummary? tryParse(Object? json) {
    if (json is! Map) return null;
    return RequestTransferSummary(
      step: _stepFrom(json['step']),
      state: _stateFrom(json['state']),
      progress: _percent(json['progress']),
      count: _int(json['count']) ?? 1,
    );
  }
}

/// Ce que le client de téléchargement dit d'une release.
class RequestTransferDownload {
  const RequestTransferDownload({
    this.progress = 0,
    this.size = 0,
    this.sizeLeft = 0,
    this.speed = 0,
    this.etaSeconds,
    this.client,
    this.clientDetail,
    this.indexer,
    this.protocol,
    this.seeds,
    this.swarmSeeds,
    this.peers,
    this.availability,
    this.grabbedAt,
    this.statusSince,
    this.lastActivityAt,
  });

  /// De 0 à 100.
  final double progress;

  /// En octets.
  final int size;
  final int sizeLeft;

  /// En octets par seconde.
  final int speed;
  final int? etaSeconds;
  final String? client;

  /// Ce que fait le client quand le statut ne le dit pas : `metadata`,
  /// `checking`, `allocating`, `moving`, `error`.
  final String? clientDetail;
  final String? indexer;
  final String? protocol;
  final int? seeds;
  final int? swarmSeeds;
  final int? peers;

  /// La part de la release que les pairs connectés détiennent : sous 1, il
  /// en manque.
  final double? availability;

  /// Quand la release a été prise, depuis quand elle est à cette étape, et
  /// quand des données ont bougé pour la dernière fois.
  final DateTime? grabbedAt;
  final DateTime? statusSince;
  final DateTime? lastActivityAt;

  factory RequestTransferDownload.fromJson(Map<String, dynamic> json) {
    return RequestTransferDownload(
      progress: _percent(json['progress']),
      size: _int(json['size']) ?? 0,
      sizeLeft: _int(json['sizeLeft']) ?? 0,
      speed: _int(json['speed']) ?? 0,
      etaSeconds: _int(json['etaSeconds']),
      client: _text(json['client']),
      clientDetail: _text(json['clientDetail']),
      indexer: _text(json['indexer']),
      protocol: _text(json['protocol']),
      seeds: _int(json['seeds']),
      swarmSeeds: _int(json['swarmSeeds']),
      peers: _int(json['peers']),
      availability: _double(json['availability']),
      grabbedAt: _date(json['grabbedAt']),
      statusSince: _date(json['statusSince']),
      lastActivityAt: _date(json['lastActivityAt']),
    );
  }
}

/// La copie d'une release dans la bibliothèque.
class RequestTransferImport {
  const RequestTransferImport({
    this.state,
    this.step,
    this.progress = 0,
    this.files = 0,
    this.filesDone = 0,
    this.bytes = 0,
    this.bytesDone = 0,
    this.current,
    this.currentProgress,
    this.speed,
    this.etaSeconds,
    this.idleSeconds,
    this.attempts = 0,
    this.nextTryAt,
    this.lastError,
    this.failure,
  });

  /// `running`, `waiting`, `retrying` ; null quand aucun import n'est prévu.
  final String? state;

  /// `preparing`, `copying`, `flushing`, `finishing`.
  final String? step;

  /// De 0 à 100, en octets placés.
  final double progress;
  final int files;
  final int filesDone;
  final int bytes;
  final int bytesDone;

  /// Le fichier en cours de copie, et où il en est de 0 à 100.
  final String? current;
  final double? currentProgress;
  final int? speed;
  final int? etaSeconds;

  /// Depuis combien de secondes rien ne s'écrit.
  final int? idleSeconds;
  final int attempts;
  final DateTime? nextTryAt;
  final String? lastError;

  /// Le code de l'échec chez sorraa (`path_not_found`, `no_room`…).
  final String? failure;

  factory RequestTransferImport.fromJson(Map<String, dynamic> json) {
    final currentProgress = json['currentProgress'];
    return RequestTransferImport(
      state: _text(json['state']),
      step: _text(json['step']),
      progress: _percent(json['progress']),
      files: _int(json['files']) ?? 0,
      filesDone: _int(json['filesDone']) ?? 0,
      bytes: _int(json['bytes']) ?? 0,
      bytesDone: _int(json['bytesDone']) ?? 0,
      current: _text(json['current']),
      currentProgress:
          currentProgress is num ? _percent(currentProgress) : null,
      speed: _int(json['speed']),
      etaSeconds: _int(json['etaSeconds']),
      idleSeconds: _int(json['idleSeconds']),
      attempts: _int(json['attempts']) ?? 0,
      nextTryAt: _date(json['nextTryAt']),
      lastError: _text(json['lastError']),
      failure: _text(json['failure']),
    );
  }
}

/// Une release en route, avec tout ce que sorraa en sait.
class RequestTransfer {
  const RequestTransfer({
    required this.id,
    required this.releaseName,
    required this.stage,
    required this.step,
    required this.state,
    required this.progress,
    this.season,
    this.episode,
    this.message,
    this.download = const RequestTransferDownload(),
    this.importJob,
  });

  final int id;
  final String releaseName;

  /// La saison et l'épisode visés ; null pour un film ou un titre entier.
  final int? season;
  final int? episode;

  /// L'étape fine de sorraa : `sent`, `queued`, `downloading`, `stalled`,
  /// `paused`, `import_waiting`, `importing`, `import_retrying`,
  /// `import_unplanned`, `import_failed`, `failed`, `missing`.
  final String stage;
  final RequestTransferStep step;
  final RequestTransferState state;

  /// De 0 à 100 : l'avancement de l'étape en cours.
  final double progress;

  /// Pourquoi la release a échoué ou disparu.
  final String? message;
  final RequestTransferDownload download;

  /// Présent à l'étape de l'import seulement.
  final RequestTransferImport? importJob;

  factory RequestTransfer.fromJson(Map<String, dynamic> json) {
    final download = json['download'];
    final importJob = json['import'];
    return RequestTransfer(
      id: _int(json['id']) ?? 0,
      releaseName: _text(json['releaseName']) ?? '',
      season: _int(json['season']),
      episode: _int(json['episode']),
      stage: _text(json['stage']) ?? '',
      step: _stepFrom(json['step']),
      state: _stateFrom(json['state']),
      progress: _percent(json['progress']),
      message: _text(json['message']),
      download: download is Map
          ? RequestTransferDownload.fromJson(
              Map<String, dynamic>.from(download))
          : const RequestTransferDownload(),
      importJob: importJob is Map
          ? RequestTransferImport.fromJson(Map<String, dynamic>.from(importJob))
          : null,
    );
  }
}

/// Le temps mis à chaque étape par une release arrivée, en secondes. MediaHub
/// le calcule ; l'app le met en forme.
class RequestTransferRecap {
  const RequestTransferRecap({
    this.waitSeconds,
    this.downloadSeconds,
    this.importSeconds,
    this.transferSeconds = 0,
    this.totalSeconds = 0,
  });

  /// De la demande à la prise d'une release ; null sans demande connue.
  final int? waitSeconds;

  /// Le téléchargement et l'import, séparés. Null ensemble quand MediaHub
  /// n'a pas vu passer la fin du téléchargement : [transferSeconds] les
  /// couvre alors tous les deux.
  final int? downloadSeconds;
  final int? importSeconds;

  /// De la prise de la release à son arrivée : toujours connu.
  final int transferSeconds;

  /// De la demande (à défaut, de la prise) à l'arrivée.
  final int totalSeconds;

  factory RequestTransferRecap.fromJson(Map<String, dynamic> json) {
    return RequestTransferRecap(
      waitSeconds: _int(json['waitSeconds']),
      downloadSeconds: _int(json['downloadSeconds']),
      importSeconds: _int(json['importSeconds']),
      transferSeconds: _int(json['transferSeconds']) ?? 0,
      totalSeconds: _int(json['totalSeconds']) ?? 0,
    );
  }
}

/// Ce qui vient d'arriver d'un titre, résumé pour une carte de « Mes
/// demandes » (`arrived` d'une demande disponible) : combien de releases,
/// quand, et le temps mis. MediaHub le rend dix heures ; la fiche, elle,
/// détaille chaque release ([RequestFinishedTransfer]).
class RequestArrival {
  const RequestArrival({
    this.count = 1,
    this.importedAt,
    this.recap = const RequestTransferRecap(),
  });

  /// Combien de releases sont arrivées.
  final int count;

  /// L'arrivée la plus récente.
  final DateTime? importedAt;

  /// Le temps mis : celui de la release quand il n'y en a qu'une ; à
  /// plusieurs, de la première prise à la dernière arrivée, sans séparer
  /// téléchargement et import.
  final RequestTransferRecap recap;

  /// Null quand le compagnon ne dit rien d'une arrivée : hors sorraa, une
  /// demande encore en route, ou arrivée depuis plus de dix heures.
  static RequestArrival? tryParse(Object? json) {
    if (json is! Map) return null;
    final recap = json['recap'];
    return RequestArrival(
      count: _int(json['count']) ?? 1,
      importedAt: _date(json['importedAt']),
      recap: recap is Map
          ? RequestTransferRecap.fromJson(Map<String, dynamic>.from(recap))
          : const RequestTransferRecap(),
    );
  }
}

/// Une release arrivée dans la bibliothèque depuis peu (`finished` de
/// `GET /api/requests/progress`). MediaHub la garde dix heures : la fiche
/// montre encore ses étapes franchies et le temps mis à chacune, au lieu de
/// s'effacer dès que tout est là.
class RequestFinishedTransfer {
  const RequestFinishedTransfer({
    required this.id,
    required this.releaseName,
    this.season,
    this.episode,
    this.size = 0,
    this.files = 0,
    this.client,
    this.indexer,
    this.protocol,
    this.importedAt,
    this.recap = const RequestTransferRecap(),
  });

  final int id;
  final String releaseName;
  final int? season;
  final int? episode;

  /// En octets.
  final int size;

  /// Combien de fichiers l'import a placés.
  final int files;
  final String? client;
  final String? indexer;
  final String? protocol;

  /// Quand la release est arrivée dans la bibliothèque du gestionnaire.
  final DateTime? importedAt;
  final RequestTransferRecap recap;

  factory RequestFinishedTransfer.fromJson(Map<String, dynamic> json) {
    final recap = json['recap'];
    return RequestFinishedTransfer(
      id: _int(json['id']) ?? 0,
      releaseName: _text(json['releaseName']) ?? '',
      season: _int(json['season']),
      episode: _int(json['episode']),
      size: _int(json['size']) ?? 0,
      files: _int(json['files']) ?? 0,
      client: _text(json['client']),
      indexer: _text(json['indexer']),
      protocol: _text(json['protocol']),
      importedAt: _date(json['importedAt']),
      recap: recap is Map
          ? RequestTransferRecap.fromJson(Map<String, dynamic>.from(recap))
          : const RequestTransferRecap(),
    );
  }
}

// Un champ absent ou d'un autre type vaut « rien », sans faire tomber la
// lecture : le suivi est sondé en continu, une réponse bancale ne doit pas
// lever d'exception dans une minuterie.
double _percent(Object? value) =>
    (value is num ? value : 0).clamp(0, 100).toDouble();

double? _double(Object? value) => value is num ? value.toDouble() : null;

int? _int(Object? value) => value is num ? value.toInt() : null;

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
