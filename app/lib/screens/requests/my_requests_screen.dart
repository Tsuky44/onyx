import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/my_request.dart';
import '../../models/request_service.dart';
import '../../services/api_client.dart';
import '../../services/notices/notices.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/responsive.dart';
import '../../widgets/global/empty_state.dart';
import '../../widgets/global/live_refresh.dart';
import '../../widgets/global/sliver_scroll_end.dart';
import '../../widgets/global/staggered_entrance.dart';
import 'request_detail_screen.dart';
import 'widgets/my_request_card.dart';
import 'widgets/request_counters.dart';
import 'widgets/request_moderation_dialogs.dart';
import 'widgets/request_search_field.dart';

/// Les demandes du compte et leur avancement, lues chez MediaHub (ADR-0073,
/// ADR-0089) : ce que l'onglet Demander envoie, on le retrouve ici jusqu'à ce
/// que ce soit disponible. Un compte que MediaHub laisse lire toutes les
/// demandes voit aussi celles des autres, et les modère s'il en a le droit.
///
/// Les demandes sont rangées par famille (en cours, en attente d'une décision,
/// terminées), sous des compteurs qui servent de filtre et une recherche par
/// titre.
///
/// [embedded] : l'écran est une vue de l'onglet Demandes, qui porte déjà le
/// titre et la recherche ([query]) ; sinon c'est une page avec sa barre.
class MyRequestsScreen extends StatefulWidget {
  const MyRequestsScreen({
    super.key,
    this.embedded = false,
    this.query = '',
    this.onChanged,
    this.sent = 0,
    this.everyone = false,
  });

  /// S'ouvre sur les demandes de tous les comptes : une notification
  /// d'administration y mène.
  final bool everyone;

  final bool embedded;

  /// La recherche tapée dans l'en-tête de l'onglet (vue [embedded]).
  final String query;

  /// Une décision de modération a changé les demandes : l'onglet relit les
  /// siennes.
  final VoidCallback? onChanged;

  /// Le compte des demandes parties depuis l'app
  /// (`MediaRequestsProvider.sent`) : quand il change, la liste se relit.
  /// L'onglet reste monté sous les autres (`ShellTabStack`) : sans lui, une
  /// demande faite depuis une recherche laissait ici la liste d'avant.
  final int sent;

  /// Les demandes terminées montrées avant « Afficher les N » : au-delà,
  /// elles repoussaient hors de l'écran celles qu'on attend encore.
  static const doneShown = 5;

  @override
  State<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

enum _Scope { mine, all }

/// Une ligne de la liste : le titre d'une famille, une demande, ou le bouton
/// qui déplie les demandes terminées.
sealed class _Row {
  const _Row();
}

class _GroupRow extends _Row {
  const _GroupRow(this.title);
  final String title;
}

class _RequestRow extends _Row {
  const _RequestRow(this.request, this.index);
  final MyRequest request;

  /// Son rang parmi les demandes, pour la cascade d'arrivée.
  final int index;
}

class _ShowAllDoneRow extends _Row {
  const _ShowAllDoneRow(this.total);
  final int total;
}

class _MyRequestsScreenState extends State<MyRequestsScreen> {
  late Future<List<MyRequest>> _requests;

  /// Les demandes relues en silence ([_refreshQuietly]) : elles prennent le
  /// pas sur le dernier chargement, sans que la liste repasse par son attente.
  List<MyRequest>? _latest;

  /// Change à chaque rechargement demandé : une relecture silencieuse partie
  /// avant ne l'écrase pas.
  int _generation = 0;

  /// Rejoue la cascade d'arrivée : à un rechargement, pas à une relecture
  /// silencieuse, où les cartes resteraient à clignoter toutes les 5 secondes.
  Object _entrance = Object();
  RequestAccess _access = RequestAccess.basic;
  late _Scope _scope = widget.everyone ? _Scope.all : _Scope.mine;
  RequestBucket _bucket = RequestBucket.all;
  bool _showAllDone = false;

  /// La recherche de la page (hors de l'onglet, qui a la sienne).
  final _search = TextEditingController();

  /// Le lot dont une décision part, par son premier identifiant.
  int? _moderating;

  /// Le serveur sait retirer une demande du compte (`request_withdraw`).
  bool _canWithdraw = false;

  @override
  void initState() {
    super.initState();
    _requests = _load();
    _loadAccess();
  }

  @override
  void didUpdateWidget(MyRequestsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sent != widget.sent) _reloadInPlace();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _query =>
      (widget.embedded ? widget.query : _search.text).trim().toLowerCase();

  bool get _decides => _scope == _Scope.all && _access.canModerate;

  Future<List<MyRequest>> _load() {
    final api = context.read<ApiClient>();
    return _scope == _Scope.all ? api.getAllRequests() : api.getMyRequests();
  }

  Future<void> _loadAccess() async {
    final api = context.read<ApiClient>();
    try {
      final access = await api.getRequestAccess();
      if (mounted) setState(() => _access = access);
    } catch (error) {
      // Sans les droits, l'écran reste celui des seules demandes du compte.
      debugPrint('MyRequestsScreen: droits illisibles ($error)');
    }
    try {
      final canWithdraw = await api.supportsRequestWithdraw();
      if (mounted && canWithdraw) setState(() => _canWithdraw = true);
    } catch (error) {
      // Serveur muet : pas de « Supprimer » sur ses demandes, rien d'autre
      // n'en dépend.
      debugPrint('MyRequestsScreen: retrait inconnu ($error)');
    }
  }

  Future<void> _reload() async {
    final next = _load();
    // Un bloc, pas une flèche : la flèche rendrait le Future affecté, et
    // setState refuse une fonction qui rend un Future.
    setState(() {
      _generation++;
      _latest = null;
      _entrance = Object();
      _requests = next;
    });
    try {
      await next;
    } catch (_) {
      // L'échec s'affiche par le FutureBuilder, avec « Réessayer ».
    }
  }

  /// Relit après un changement venu de l'app (décision, retrait, demande
  /// envoyée) en gardant la liste montrée. [_reload] la remplaçait par
  /// l'attente : la liste était reconstruite, et revenait en haut à chaque
  /// suppression. Un échec retombe sur [_reload], qui dit l'erreur.
  Future<void> _reloadInPlace() async {
    final generation = ++_generation;
    try {
      final requests = await _load();
      if (!mounted || generation != _generation) return;
      setState(() => _latest = requests);
    } catch (error) {
      debugPrint('MyRequestsScreen: relecture sur place ratée ($error)');
      if (mounted && generation == _generation) await _reload();
    }
  }

  /// Relit les demandes sans repasser par le chargement ni rejouer la
  /// cascade : le parcours d'une demande en route avance sous les yeux. Un
  /// échec remonte à [LiveRefresh], qui garde la liste montrée.
  Future<void> _refreshQuietly() async {
    final generation = _generation;
    final requests = await _load();
    // Un rechargement est parti entre-temps (décision, autre périmètre) :
    // c'est lui qui dit vrai.
    if (!mounted || generation != _generation) return;
    setState(() => _latest = requests);
  }

  void _switchScope(_Scope scope) {
    if (scope == _scope) return;
    _scope = scope;
    _bucket = RequestBucket.all;
    _showAllDone = false;
    _reload();
  }

  String _errorText(Object? error, String fallback) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['error'] is String) {
        return data['error'] as String;
      }
    }
    return fallback;
  }

  Future<void> _moderate(MyRequest request, RequestModeration action) async {
    String? reason;
    if (action == RequestModeration.decline) {
      reason = await askDeclineReason(context, request.title);
      if (reason == null) return;
    } else if (action == RequestModeration.delete) {
      if (!await confirmDeleteRequest(context, request.title)) return;
    }
    if (!mounted) return;
    final api = context.read<ApiClient>();
    setState(() => _moderating = request.requestIds.first);
    try {
      // Dans « Les miennes », supprimer est retirer sa propre demande : pas
      // besoin du droit de modérer.
      if (action == RequestModeration.delete && _scope == _Scope.mine) {
        await api.withdrawRequests(request.requestIds);
      } else {
        await api.moderateRequests(request.requestIds, action, reason: reason);
      }
      Notices.confirm(switch (action) {
        RequestModeration.approve => tr('Demande approuvée.'),
        RequestModeration.decline => tr('Demande refusée.'),
        RequestModeration.delete => tr('Demande supprimée.'),
      });
      widget.onChanged?.call();
      await _reloadInPlace();
    } catch (error) {
      debugPrint('MyRequestsScreen: modération refusée ($error)');
      Notices.confirm(
          _errorText(
              error, tr('Le service de demandes n’a pas pris la décision.')),
          error: true);
    } finally {
      if (mounted) setState(() => _moderating = null);
    }
  }

  MyRequestActions _actionsFor(MyRequest request) {
    if (request.requestIds.isEmpty) return const MyRequestActions();
    // Ses propres demandes : chacun les supprime, quel que soit son rôle.
    if (_scope == _Scope.mine) {
      return MyRequestActions(
        onDelete: _canWithdraw
            ? () => _moderate(request, RequestModeration.delete)
            : null,
      );
    }
    final decides = _access.canModerate && request.awaitsDecision;
    return MyRequestActions(
      onApprove:
          decides ? () => _moderate(request, RequestModeration.approve) : null,
      onDecline:
          decides ? () => _moderate(request, RequestModeration.decline) : null,
      onDelete: _access.canDelete
          ? () => _moderate(request, RequestModeration.delete)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = AppLayout.pagePadding(context);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.embedded)
          Padding(
            padding: EdgeInsets.fromLTRB(padding, 8, padding, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: RequestSearchField(
                  controller: _search,
                  hint: tr('Rechercher dans les demandes…'),
                  onChanged: () => setState(() {}),
                ),
              ),
            ),
          ),
        if (_access.canReadAll)
          Padding(
            padding: EdgeInsets.fromLTRB(padding, 8, padding, 4),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(tr('Les miennes')),
                  selected: _scope == _Scope.mine,
                  onSelected: (_) => _switchScope(_Scope.mine),
                ),
                ChoiceChip(
                  label: Text(tr('Tous les comptes')),
                  selected: _scope == _Scope.all,
                  onSelected: (_) => _switchScope(_Scope.all),
                ),
              ],
            ),
          ),
        if (_unlinkedNotice)
          Padding(
            padding: EdgeInsets.fromLTRB(padding, 12, padding, 0),
            child: Text(
              _unlinkedText(RequestService.parse(_access.service)),
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ),
        Expanded(child: _TopFade(child: _list(padding))),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_scope == _Scope.all
            ? tr('Toutes les demandes')
            : tr('Mes demandes')),
      ),
      body: body,
    );
  }

  /// Le compte n'a pas d'homonyme chez le compagnon, et « Les miennes » n'est
  /// pas ce qu'il attend. Un MediaHub qui retrouve ses demandes par son nom
  /// n'a rien à lui dire.
  bool get _unlinkedNotice =>
      _scope == _Scope.mine && !_access.linked && !_access.requestsByName;

  /// Ce que vaut un compte sans homonyme chez le compagnon : un MediaHub
  /// d'avant ne retrouve pas ses demandes, Overseerr et Jellyseerr les rangent
  /// avec celles du compte de la clé (ADR-0136).
  String _unlinkedText(RequestService service) => service.isSeerr
      ? tr(
          '{0} n’a pas de compte à votre nom : vos demandes passent par le '
          'compte de sa clé, avec celles des autres comptes sans homonyme.',
          [service.label])
      : tr('MediaHub n’a pas de compte à votre nom : vos demandes '
          'partent, mais ne se retrouvent pas ici.');

  String get _pendingTitle =>
      _decides ? tr('À approuver') : tr('En attente d’approbation');

  /// Les lignes de la liste : les demandes de la famille choisie qui portent
  /// la recherche, rangées par famille. Qui modère voit d'abord ce qui attend
  /// sa décision ; les autres, ce qui est en route.
  List<_Row> _rows(List<MyRequest> requests) {
    final query = _query;
    final kept = [
      for (final request in requests)
        if (_bucket.holds(request) &&
            (query.isEmpty || request.title.toLowerCase().contains(query)))
          request,
    ];
    List<MyRequest> of(bool Function(RequestBucket) test) => [
          for (final r in kept)
            if (test(RequestBucket.of(r))) r
        ];
    final active = of((b) => b == RequestBucket.active);
    final pending = of((b) => b == RequestBucket.pending);
    final ended =
        of((b) => b == RequestBucket.available || b == RequestBucket.declined);
    // Ce qui vient d'arriver passe en tête des terminées : son récap ne se
    // perd pas sous le pli, derrière des demandes faites plus récemment.
    final done = [
      for (final r in ended)
        if (r.justArrived) r,
      for (final r in ended)
        if (!r.justArrived) r,
    ];
    // Replier n'a de sens que dans la vue d'ensemble : un filtre ou une
    // recherche veut voir tout ce qu'il a trouvé.
    final folds = !_showAllDone &&
        _bucket == RequestBucket.all &&
        query.isEmpty &&
        done.length > MyRequestsScreen.doneShown;

    final rows = <_Row>[];
    var index = 0;
    void group(String title, List<MyRequest> items) {
      if (items.isEmpty) return;
      rows.add(_GroupRow(title));
      for (final request in items) {
        rows.add(_RequestRow(request, index++));
      }
    }

    final inFlight = [
      (tr('En cours'), active),
      (_pendingTitle, pending),
    ];
    for (final (title, items) in _decides ? inFlight.reversed : inFlight) {
      group(title, items);
    }
    group(tr('Terminées'),
        folds ? done.sublist(0, MyRequestsScreen.doneShown) : done);
    if (folds) rows.add(_ShowAllDoneRow(done.length));
    return rows;
  }

  Widget _list(double padding) {
    return FutureBuilder<List<MyRequest>>(
      future: _requests,
      builder: (context, snapshot) {
        final latest = _latest;
        if (latest == null) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LoadingView();
          }
          if (snapshot.hasError) {
            return ErrorStateView(
                message: _errorText(
                    snapshot.error, tr('Impossible de charger vos demandes.')),
                onRetry: _reload);
          }
        }
        final requests = latest ?? snapshot.data ?? const <MyRequest>[];
        // Tant qu'une demande est en route, la liste se relit seule : son
        // parcours suit le téléchargement et l'import sans qu'on la rouvre.
        // Au retour sur l'onglet elle se relit toujours, même vide : une
        // demande faite ailleurs entre-temps y apparaît.
        return LiveRefresh(
          active: requests.any((request) => request.isInFlight),
          onReturn: true,
          onRefresh: _refreshQuietly,
          child: _content(requests, padding),
        );
      },
    );
  }

  /// La liste rangée, ou le mot d'un compte qui n'a encore rien demandé.
  Widget _content(List<MyRequest> requests, double padding) {
    if (requests.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.request,
        title: tr('Aucune demande'),
        message: _scope == _Scope.all
            ? tr('Aucun compte n’a encore rien demandé.')
            : tr('Ce que vous demandez depuis l’onglet Demander '
                'apparaît ici, avec son avancement.'),
      );
    }
    // Une famille vidée par une décision ne garde pas son filtre.
    if (_bucket != RequestBucket.all && !requests.any(_bucket.holds)) {
      _bucket = RequestBucket.all;
    }
    final rows = _rows(requests);
    return RefreshIndicator(
      onRefresh: _reload,
      child: StaggeredEntranceScope(
        playKey: _entrance,
        maxAnimated: 8,
        child: ListView.builder(
          scrollCacheExtent: AppLayout.imageCacheExtent(context),
          padding: EdgeInsets.fromLTRB(
              padding, 16, padding, SliverScrollEnd.extentOf(context, 32)),
          // Les compteurs, les lignes, puis le mot d'une recherche vide.
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return RequestCounters(
                requests: requests,
                selected: _bucket,
                pendingLabel:
                    _decides ? tr('À approuver') : tr('En attente'),
                onSelected: (bucket) => setState(() {
                  _bucket = bucket;
                  _showAllDone = false;
                }),
              );
            }
            if (rows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(top: 48),
                child: Text(
                  tr('Aucune demande ne porte ce titre.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              );
            }
            return switch (rows[i - 1]) {
              _GroupRow(:final title) => _GroupTitle(title: title),
              _RequestRow(:final request, :final index) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: StaggeredEntrance(
                    index: index,
                    child: MyRequestCard(
                      request: request,
                      showRequester: _scope == _Scope.all,
                      actions: _actionsFor(request),
                      busy: _moderating != null &&
                          request.requestIds.isNotEmpty &&
                          request.requestIds.first == _moderating,
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => RequestDetailScreen(
                                  item: request.toRequestItem()))),
                    ),
                  ),
                ),
              _ShowAllDoneRow(:final total) => Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _showAllDone = true),
                    child: Text(tr('Afficher les {0}', [total])),
                  ),
                ),
            };
          },
        ),
      ),
    );
  }
}

/// Le titre d'une famille de demandes, en petites capitales.
class _GroupTitle extends StatelessWidget {
  const _GroupTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Semantics(
        header: true,
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Le haut de la liste s'efface sur ses premiers points : les demandes
/// passent sous les boutons du compte sans arête franche, comme les affiches
/// sous l'en-tête de « Découvrir » (`PinnedHeaderBackdrop`).
class _TopFade extends StatelessWidget {
  const _TopFade({required this.child});

  final Widget child;

  static const double _fade = 16;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Color(0x00000000), Color(0xFF000000)],
        stops: [0, rect.height <= 0 ? 0 : (_fade / rect.height).clamp(0.0, 1.0)],
      ).createShader(rect),
      child: child,
    );
  }
}
