import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../models/media_request.dart';
import '../models/my_request.dart';
import '../models/request_catalog_filters.dart';
import '../models/request_progress.dart';
import '../models/request_release.dart';
import '../services/api_client.dart';
import '../services/notices/request_arrivals.dart';
import '../l10n/tr.dart';

class MediaRequestsProvider extends ChangeNotifier {
  final ApiClient apiClient;

  MediaRequestsProvider(this.apiClient);

  List<RequestMediaItem> _items = const [];
  String _type = 'all';
  String _query = '';
  RequestCatalogFilters _filters = RequestCatalogFilters.defaults;
  int _page = 0;
  int _totalPages = 1;
  int _loadGeneration = 0;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _errorMessage;

  /// Les pages suivantes, demandées dès que la précédente est là.
  ///
  /// [loadMore] attendait d'être à 900 px du bas pour demander la page, puis
  /// les affiches se téléchargeaient à l'affichage : chaque lot arrivait avec
  /// un trou de cartes vides. Deux pages d'avance, parce qu'une grille de
  /// bureau (6 à 8 colonnes) n'en fait que trois rangées.
  final Map<int, Future<RequestCatalogPage>> _ahead = {};
  static const _pagesAhead = 2;

  /// Appelé avec les cartes de chaque page préchargée : l'écran y chauffe
  /// les affiches à la taille où il les dessine.
  void Function(List<RequestMediaItem> items)? onPagePrefetched;

  List<RequestMediaItem> get items => _items;
  String get type => _type;
  String get query => _query;
  RequestCatalogFilters get filters => _filters;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _page < _totalPages;
  String? get errorMessage => _errorMessage;

  /// Vide le catalogue de demandes du serveur précédent, chargement en cours
  /// compris — d'où l'incrément de génération, qui fait retomber dans le vide
  /// la réponse partie avant la bascule. Voir [HomeProvider.reset].
  void reset() {
    _loadGeneration++;
    _ahead.clear();
    _access = null;
    _mineGeneration++;
    _mineWatched = false;
    _mine = const [];
    _mineShown = '';
    _companionGeneration++;
    _companionConfigured = null;
    _checkingCompanion = false;
    _items = const [];
    _type = 'all';
    _query = '';
    _filters = RequestCatalogFilters.defaults;
    _page = 0;
    _totalPages = 1;
    _isLoading = false;
    _isLoadingMore = false;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> load({
    String? type,
    String? query,
    RequestCatalogFilters? filters,
  }) async {
    _type = type ?? _type;
    _query = query?.trim() ?? _query;
    if (filters != null) {
      _filters = filters;
    }
    _page = 0;
    _totalPages = 1;
    _items = const [];
    _errorMessage = null;
    _isLoading = true;
    // Un loadMore parti avant ce chargement ne remettra jamais son drapeau à
    // zéro (sa génération est périmée) : sans ce reset, la grille neuve
    // gardait un spinner en bas et refusait toute page suivante.
    _isLoadingMore = false;
    _ahead.clear();
    final generation = ++_loadGeneration;
    notifyListeners();

    try {
      final result = await _fetch(1);
      if (generation != _loadGeneration) return;
      _items = result.results;
      _page = result.page;
      _totalPages = result.totalPages;
      _prefetch(_page + 1, _totalPages);
    } catch (error) {
      if (generation != _loadGeneration) return;
      _errorMessage = _messageFor(error);
    } finally {
      if (generation == _loadGeneration) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMore() async {
    if (_isLoading || _isLoadingMore || !hasMore) return;
    _isLoadingMore = true;
    final generation = _loadGeneration;
    notifyListeners();

    try {
      final next = _page + 1;
      final ahead = _ahead.remove(next);
      // Une page préchargée en échec est redemandée : l'erreur ne s'affiche
      // que si ce second essai échoue aussi.
      final result = ahead == null
          ? await _fetch(next)
          : await ahead.then((page) => page,
              onError: (Object _) => _fetch(next));
      if (generation != _loadGeneration) return;
      final known =
          _items.map((item) => '${item.mediaType.name}:${item.id}').toSet();
      _items = [
        ..._items,
        ...result.results
            .where((item) => known.add('${item.mediaType.name}:${item.id}')),
      ];
      _page = result.page;
      _totalPages = result.totalPages;
      _prefetch(_page + 1, _totalPages);
    } catch (error) {
      if (generation == _loadGeneration) _errorMessage = _messageFor(error);
    } finally {
      if (generation == _loadGeneration) {
        _isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<RequestCatalogPage> _fetch(int page) => apiClient.getRequestCatalog(
        page: page,
        type: _type,
        query: _query,
        filters: _filters,
      );

  /// Précharge [page] s'il reste une place dans [_ahead], puis la suivante
  /// quand elle arrive. Une page déjà en route prolonge seulement la chaîne.
  void _prefetch(int page, int totalPages) {
    if (page > totalPages) return;
    final generation = _loadGeneration;
    final known = _ahead[page];
    if (known != null) {
      known.then((value) {
        if (generation == _loadGeneration && identical(_ahead[page], known)) {
          _prefetch(page + 1, value.totalPages);
        }
      }, onError: (Object _) {
        // loadMore redemandera cette page et affichera l'erreur s'il le faut.
      });
      return;
    }
    if (_ahead.length >= _pagesAhead) return;
    final pending = _fetch(page);
    _ahead[page] = pending;
    pending.then((value) {
      if (generation != _loadGeneration || !identical(_ahead[page], pending)) {
        return;
      }
      onPagePrefetched?.call(value.results);
      _prefetch(page + 1, value.totalPages);
    }, onError: (Object _) {
      // Rien à montrer tant qu'on n'est pas en bas : loadMore la redemandera.
    });
  }

  Future<RequestMediaDetails> loadDetails(RequestMediaItem item) {
    return apiClient.getRequestMediaDetails(item.id, item.mediaType);
  }

  /// Le téléchargement et l'import du titre chez MediaHub, ou `null`.
  Future<RequestProgress?> loadProgress(int tmdbId, RequestMediaType type) {
    return apiClient.getRequestProgress(tmdbId, type);
  }

  /// Relance l'import d'une release du suivi dont l'import a échoué.
  Future<void> retryImport(int transferId) =>
      apiClient.retryRequestImport(transferId);

  Future<List<RequestEpisode>> loadSeasonEpisodes(
      int tmdbId, int seasonNumber) {
    return apiClient.getRequestSeasonEpisodes(tmdbId, seasonNumber);
  }

  /// Les droits du compte chez le compagnon, lus une fois par serveur : les
  /// panneaux de saison les demandent à chaque ouverture. Un échec ne se
  /// retient pas (le prochain panneau réessaie) et vaut « rien de plus que
  /// demander » : une panne ne propose pas ce qu'elle ne peut pas vérifier.
  Future<RequestAccess> loadAccess() {
    return _access ??= apiClient.getRequestAccess().catchError((Object _) {
      _access = null;
      return RequestAccess.basic;
    });
  }

  Future<RequestAccess>? _access;

  /// Les demandes du compte, pour le bandeau « Vos demandes en cours » et le
  /// compte de l'onglet « Mes demandes ». Vide tant que [refreshMine] n'a pas
  /// répondu, et sur un serveur qui ne relaie pas les demandes.
  List<MyRequest> get mine => _mine;

  /// Celles qui ne sont ni arrivées ni refusées : ce qu'on attend encore.
  List<MyRequest> get inFlight => [
        for (final request in _mine)
          if (request.isInFlight) request
      ];

  List<MyRequest> _mine = const [];
  int _mineGeneration = 0;

  /// Ce que les écrans montrent de [_mine] ([_shownOf]), pour ne les prévenir
  /// que d'un vrai changement.
  String _mineShown = '';

  /// Ce que le bandeau, le compte de l'onglet et les pastilles des affiches
  /// lisent d'une liste de demandes : statut, avancement, étape en cours.
  static String _shownOf(List<MyRequest> requests) {
    final buffer = StringBuffer();
    for (final request in requests) {
      final transfer = request.transfer;
      buffer
        ..write(request.mediaType.name)
        ..write(request.tmdbId)
        ..write(request.status.name)
        ..write(request.progress)
        ..write(transfer?.step.name)
        ..write(transfer?.state.name)
        ..write(transfer?.progress)
        ..write(transfer?.count)
        // Ce qui vient d'arriver : son récap s'affiche sur la carte.
        ..write(request.arrived?.count)
        ..write(request.arrived?.recap.totalSeconds)
        ..write(request.waitingMessage)
        ..write(request.seasons)
        ..write(request.title)
        ..write('|');
    }
    return buffer.toString();
  }

  /// Un écran montre ces demandes : une demande envoyée les fait relire.
  bool _mineWatched = false;

  /// Relit les demandes du compte. Une panne garde la liste d'avant : le
  /// bandeau est un rappel, « Mes demandes » dira l'erreur.
  Future<void> refreshMine() async {
    final generation = ++_mineGeneration;
    _mineWatched = true;
    try {
      final requests = await apiClient.getMyRequests();
      if (generation != _mineGeneration) return;
      // L'onglet relit ses demandes toutes les quelques secondes tant qu'une
      // d'elles est en route : sans changement, rien n'est à redessiner.
      final shown = _shownOf(requests);
      final changed = shown != _mineShown;
      if (changed) announceRequestArrivals(_mine, requests);
      _mine = requests;
      _mineShown = shown;
      if (changed) notifyListeners();
    } catch (error) {
      debugPrint('MediaRequestsProvider: demandes du compte illisibles '
          '($error)');
    }
  }

  /// MediaHub (ou OnyxHub) est réglé sur ce serveur. Sans lui, rien de ce que
  /// montre l'onglet Demandes ne peut être demandé : la coquille le retire,
  /// comme sans le droit request_media.
  ///
  /// Lu une fois par serveur, au premier appel. Tant que la réponse n'est pas
  /// là, et après une panne passagère (424, réseau), l'onglet reste : seul le
  /// 503 « pas de compagnon » du serveur le retire (ADR-0077).
  bool get companionConfigured {
    if (_companionConfigured == null && !_checkingCompanion) {
      unawaited(recheckCompanion());
    }
    return _companionConfigured ?? true;
  }

  bool? _companionConfigured;
  bool _checkingCompanion = false;
  int _companionGeneration = 0;

  /// Relit l'état du compagnon, par exemple après l'avoir réglé.
  Future<void> recheckCompanion() async {
    final generation = ++_companionGeneration;
    _checkingCompanion = true;
    bool configured;
    try {
      final access = await apiClient.getRequestAccess();
      if (generation == _companionGeneration) _access = Future.value(access);
      configured = true;
    } on DioException catch (error) {
      configured = error.response?.statusCode != 503;
    } catch (_) {
      // Une réponse illisible ne prouve pas l'absence du compagnon : l'onglet
      // reste, et ses écrans diront l'erreur.
      configured = true;
    }
    if (generation != _companionGeneration) return;
    _checkingCompanion = false;
    if (_companionConfigured == configured) return;
    _companionConfigured = configured;
    notifyListeners();
  }

  /// Les releases d'une saison ou d'un épisode (recherche interactive).
  Future<List<RequestRelease>> loadReleases(RequestReleaseTarget target) {
    return apiClient.getRequestReleases(target);
  }

  /// Envoie [release] au téléchargement.
  Future<void> grabRelease(
      RequestReleaseTarget target, RequestRelease release) async {
    await apiClient.grabRequestRelease(target, release);
    _noteSent();
    notifyListeners();
  }

  /// Le compte des demandes et des releases parties depuis l'app. « Mes
  /// demandes » reste monté sous les autres onglets : il le lit pour se
  /// relire quand une demande part d'une fiche ouverte ailleurs.
  int get sent => _sent;
  int _sent = 0;

  /// Une demande vient de partir : le bandeau « Vos demandes en cours » la
  /// gagne tout de suite, sur les écrans qui le montrent.
  void _noteSent() {
    _sent++;
    if (_mineWatched) unawaited(refreshMine());
  }

  /// Des demandes sont parties en lot, par le serveur (une liste, une saga).
  void noteBatchSent() {
    _noteSent();
    notifyListeners();
  }

  Future<void> request(RequestMediaItem item, {List<int>? seasons}) async {
    await apiClient.requestMedia(item, seasons: seasons);
    _noteSent();
    _items = [
      for (final current in _items)
        if (current.id == item.id && current.mediaType == item.mediaType)
          RequestMediaItem(
            id: current.id,
            mediaType: current.mediaType,
            title: current.title,
            overview: current.overview,
            posterPath: current.posterPath,
            backdropPath: current.backdropPath,
            releaseDate: current.releaseDate,
            rating: current.rating,
            status: RequestMediaStatus.processing,
          )
        else
          current,
    ];
    notifyListeners();
  }

  String _messageFor(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map<String, dynamic> && data['error'] is String) {
        return data['error'] as String;
      }
      if (error.response?.statusCode == 503) {
        return tr('TMDB nest pas configuré. Vérifiez TMDB_API_KEY.');
      }
    }
    return tr('Impossible de charger les médias.');
  }
}
