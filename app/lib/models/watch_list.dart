import '../l10n/tr.dart';
import 'media.dart';
import 'media_request.dart';

/// Les listes d'un compte : « À regarder plus tard » et les siennes, partagées
/// ou non avec les autres comptes du serveur (ADR-0070).
enum WatchListKind {
  /// La liste que chaque compte a d'office : elle ne se renomme ni ne se
  /// supprime.
  watchLater,
  custom;

  static WatchListKind parse(String? wire) =>
      wire == 'watch_later' ? WatchListKind.watchLater : WatchListKind.custom;
}

/// Ce qu'une liste range : un film ou une série.
enum WatchListMediaType {
  movie,
  show;

  static WatchListMediaType parse(String? wire) =>
      wire == 'show' ? WatchListMediaType.show : WatchListMediaType.movie;

  String get wire => name;
}

/// Ce qu'un invité peut faire d'une liste (ADR-0129).
enum WatchListRole {
  /// Il y ajoute et en retire des titres.
  editor,

  /// Il la voit, même privée, sans la modifier.
  viewer;

  /// Un serveur d'avant les rôles (ADR-0127) n'en envoie pas : ses invités
  /// remplissent tous la liste.
  static WatchListRole parse(String? value) =>
      value == 'viewer' ? WatchListRole.viewer : WatchListRole.editor;

  String get wire => name;
}

/// Un compte du serveur tel qu'une liste le montre : un invité, à la remplir
/// ou à la voir (ADR-0127, ADR-0129), ou quelqu'un qu'on peut inviter.
class WatchListMember {
  const WatchListMember({
    required this.id,
    required this.username,
    this.avatar = '',
    this.role = WatchListRole.editor,
  });

  final int id;
  final String username;

  /// L'image de profil, au format de l'ADR-0078 (vide : l'initiale).
  final String avatar;

  /// Le rôle de l'invité ; sans objet pour un compte qu'on peut inviter.
  final WatchListRole role;

  factory WatchListMember.fromJson(Map<String, dynamic> json) =>
      WatchListMember(
        id: (json['id'] as num?)?.toInt() ?? 0,
        username: json['username'] as String? ?? '',
        avatar: json['avatar'] as String? ?? '',
        role: WatchListRole.parse(json['role'] as String?),
      );
}

class WatchListOwner {
  const WatchListOwner({required this.id, required this.username});

  final int id;
  final String username;

  factory WatchListOwner.fromJson(Map<String, dynamic> json) => WatchListOwner(
        id: (json['id'] as num?)?.toInt() ?? 0,
        username: json['username'] as String? ?? '',
      );
}

/// Le résumé d'une liste : ce que montrent la page des listes et la feuille
/// « Ajouter à une liste ».
class WatchList {
  const WatchList({
    required this.id,
    required this.kind,
    required this.name,
    required this.description,
    required this.isShared,
    required this.isMine,
    required this.owner,
    required this.itemCount,
    required this.posters,
    this.canEdit = false,
    bool? canManage,
    this.isMember = false,
    this.memberCount = 0,
    this.updatedAt,
    this.containsItemId,
    this.watchedCount,
    this.onServerCount,
    this.nextItem,
  }) : canManage = canManage ?? isMine;

  final int id;
  final WatchListKind kind;
  final String name;
  final String description;
  final bool isShared;
  final bool isMine;

  /// Le compte peut y ajouter et en retirer des titres : la liste est à lui,
  /// son propriétaire l'a invité à la remplir, ou il la gère ([canManage]).
  final bool canEdit;

  /// Le compte peut la renommer, la partager, y inviter et la supprimer : la
  /// liste est à lui, ou il administre les comptes du serveur et la voit (ADR
  /// 2026-12-07-fytroz-un-administrateur-gere-les-listes-qu-il-voit). Un
  /// serveur d'avant cette règle ne le dit pas : seul le propriétaire gère.
  final bool canManage;

  /// Le compte y est invité, à la remplir ou à la voir : il peut la quitter.
  final bool isMember;

  /// Combien de comptes le propriétaire a invités, à la remplir ou à la voir.
  final int memberCount;
  final WatchListOwner owner;
  final int itemCount;

  /// Les affiches des derniers ajouts, quatre au plus.
  final List<String> posters;
  final DateTime? updatedAt;

  /// L'élément de cette liste qui porte le titre demandé, 0 s'il n'y est pas ;
  /// null quand rien n'a été demandé.
  final int? containsItemId;

  /// Combien de titres le compte qui lit a vus ; null quand le serveur ne le
  /// dit pas (serveur d'avant l'ADR-0159). Le serveur tranche ce qu'est « vu » :
  /// un film terminé, une série dont chaque épisode présent l'est.
  final int? watchedCount;

  /// Combien de titres le serveur a ; null comme [watchedCount].
  final int? onServerCount;

  /// Le premier titre du serveur que le compte n'a pas vu, dans l'ordre
  /// d'ajout ; null quand il a tout vu ou que le serveur ne le dit pas.
  final WatchListNext? nextItem;

  bool get isWatchLater => kind == WatchListKind.watchLater;

  /// Le compte y est invité à la remplir. Un administrateur peut écrire dans
  /// toute liste qu'il voit sans y être invité : celles-là ne se proposent pas
  /// quand il range un titre, et ne s'annoncent pas « à enrichir ».
  bool get isGuestEditor => !isMine && isMember && canEdit;

  /// Le compte peut encore lire la liste. Faux après qu'un administrateur a
  /// rendu privée la liste d'un autre où il n'est pas invité : elle n'existe
  /// plus pour lui.
  bool get isReadable => isMine || isShared || isMember;

  /// Le serveur a donné la progression : la vue large peut la montrer.
  bool get hasProgress => watchedCount != null && onServerCount != null;

  /// Les titres que le serveur n'a pas : ceux qu'on peut demander.
  int get toRequestCount => onServerCount == null
      ? 0
      : (itemCount - onServerCount!).clamp(0, itemCount);

  /// La part des titres de la liste déjà vus, de 0 à 1 : « N vus sur M », M
  /// comptant aussi ce qu'il reste à demander. 0 pour une liste vide.
  double get watchedFraction {
    final watched = watchedCount;
    if (watched == null || itemCount <= 0) return 0;
    return (watched / itemCount).clamp(0.0, 1.0);
  }

  /// Le nom à afficher : celui de « À regarder plus tard » suit la langue de
  /// l'interface, le serveur n'en range qu'une version.
  String get displayName => isWatchLater ? tr('À regarder plus tard') : name;

  /// Un élément en cours d'ajout porte un identifiant négatif : il compte
  /// déjà comme présent.
  bool get contains => (containsItemId ?? 0) != 0;

  factory WatchList.fromJson(Map<String, dynamic> json) => WatchList(
        id: (json['id'] as num).toInt(),
        kind: WatchListKind.parse(json['kind'] as String?),
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        isShared: json['is_shared'] as bool? ?? false,
        isMine: json['is_mine'] as bool? ?? false,
        canEdit: json['can_edit'] as bool? ?? false,
        canManage: json['can_manage'] as bool?,
        // Un serveur d'avant les rôles (ADR-0127) ne dit pas `is_member` :
        // chez lui, un invité est celui qui remplit la liste d'un autre.
        isMember: json['is_member'] as bool? ??
            ((json['can_edit'] as bool? ?? false) &&
                !(json['is_mine'] as bool? ?? false)),
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
        owner: WatchListOwner.fromJson(
            Map<String, dynamic>.from(json['owner'] as Map? ?? const {})),
        itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
        posters: (json['posters'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
        containsItemId: (json['contains_item_id'] as num?)?.toInt(),
        watchedCount: (json['watched_count'] as num?)?.toInt(),
        onServerCount: (json['on_server_count'] as num?)?.toInt(),
        nextItem: json['next_item'] is Map
            ? WatchListNext.fromJson(
                Map<String, dynamic>.from(json['next_item'] as Map))
            : null,
      );

  /// La même liste avec un titre de plus ou de moins, en attendant que le
  /// serveur confirme.
  WatchList withMembership(int itemId) => WatchList(
        id: id,
        kind: kind,
        name: name,
        description: description,
        isShared: isShared,
        isMine: isMine,
        canEdit: canEdit,
        canManage: canManage,
        isMember: isMember,
        memberCount: memberCount,
        owner: owner,
        itemCount: itemCount +
            (itemId != 0 && !contains
                ? 1
                : itemId == 0 && contains
                    ? -1
                    : 0),
        posters: posters,
        updatedAt: updatedAt,
        containsItemId: itemId,
        watchedCount: watchedCount,
        onServerCount: onServerCount,
        nextItem: nextItem,
      );
}

/// Le prochain titre à regarder d'une liste, du serveur : de quoi l'afficher
/// et le lancer (ADR-0159).
class WatchListNext {
  const WatchListNext({
    required this.id,
    required this.mediaId,
    required this.mediaType,
    required this.title,
    required this.posterUrl,
    required this.releaseDate,
    this.seasonNumber = 0,
  });

  final int id;

  /// La fiche du serveur, que « Lire » lance.
  final int mediaId;
  final WatchListMediaType mediaType;
  final String title;
  final String posterUrl;
  final String releaseDate;

  /// L'élément est cette saison de la série : « Lire » lance son prochain
  /// épisode. 0 pour un titre entier.
  final int seasonNumber;

  /// « Loki · Saison 2 » pour une saison rangée seule, le titre sinon.
  String get fullTitle {
    final season = watchListSeasonLabel(seasonNumber);
    return season == null ? title : '$title · $season';
  }

  String? get year =>
      releaseDate.length >= 4 ? releaseDate.substring(0, 4) : null;

  factory WatchListNext.fromJson(Map<String, dynamic> json) => WatchListNext(
        id: (json['id'] as num?)?.toInt() ?? 0,
        mediaId: (json['media_id'] as num?)?.toInt() ?? 0,
        mediaType: WatchListMediaType.parse(json['media_type'] as String?),
        title: json['title'] as String? ?? '',
        posterUrl: json['poster_url'] as String? ?? '',
        releaseDate: json['release_date'] as String? ?? '',
        seasonNumber: (json['season_number'] as num?)?.toInt() ?? 0,
      );
}

/// « Saison 2 » : ce qui distingue, partout, une saison rangée seule de sa
/// série. Null pour un titre entier.
String? watchListSeasonLabel(int seasonNumber) =>
    seasonNumber > 0 ? tr('Saison {0}', [seasonNumber]) : null;

/// Un film, une série ou une saison d'une série dans une liste, sur le
/// serveur ou pas encore.
class WatchListItem {
  const WatchListItem({
    required this.id,
    required this.mediaType,
    required this.tmdbId,
    required this.title,
    required this.posterUrl,
    required this.releaseDate,
    required this.mediaId,
    this.addedAt,
    this.media,
    this.watched = false,
    this.episodesWatched = 0,
    this.episodesTotal = 0,
    this.nextEpisodeSeason = 0,
    this.nextEpisodeNumber = 0,
    this.sectionId = 0,
    this.position = 0,
    this.seasonNumber = 0,
  });

  final int id;
  final WatchListMediaType mediaType;
  final int tmdbId;

  /// L'élément est cette saison de la série, 0 pour un titre entier. Une
  /// série et chacune de ses saisons sont des éléments distincts, rangés où
  /// l'on veut ; [title], [posterUrl] et [media] restent ceux de la série, et
  /// « vu » comme les épisodes ne comptent que cette saison (ADR
  /// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).
  final int seasonNumber;

  String? get seasonLabel => watchListSeasonLabel(seasonNumber);

  /// Le nom à lire quand le titre seul ne suffit pas : « Loki · Saison 2 ».
  String get fullTitle =>
      seasonLabel == null ? title : '$title · $seasonLabel';
  final String title;
  final String posterUrl;
  final String releaseDate;
  final DateTime? addedAt;

  /// La catégorie où le titre est rangé, 0 hors catégorie, et sa place dans
  /// l'ordre choisi à la main, la plus petite en tête. Tous deux à 0 pour un
  /// serveur d'avant les catégories.
  final int sectionId;
  final int position;

  /// La fiche du serveur, 0 quand il n'a pas (ou plus) ce titre.
  final int mediaId;

  /// Cette fiche, avec la progression du compte qui lit la liste.
  final HomeMediaItem? media;

  /// Le compte qui lit a vu ce titre. Le serveur tranche (un film terminé, une
  /// série dont chaque épisode présent l'est) ; faux pour un titre qu'il n'a
  /// pas, et pour un serveur d'avant l'ADR-0159.
  final bool watched;

  /// Où le compte en est d'une série : ses épisodes terminés, sur ceux que le
  /// serveur a, et le premier qui lui reste (0 quand il a tout vu). Le serveur
  /// les calcule (ADR-0162) ; tous à 0 pour un film, une série que le serveur
  /// n'a pas, et un serveur d'avant l'ADR-0162.
  final int episodesWatched;
  final int episodesTotal;
  final int nextEpisodeSeason;
  final int nextEpisodeNumber;

  /// Une série commencée et pas finie : la seule dont l'affiche dit où l'on en
  /// est. Une série jamais lancée ou entièrement vue n'a rien à ajouter à son
  /// affiche (la coche de « vu » suffit à la seconde).
  bool get isShowInProgress =>
      mediaType == WatchListMediaType.show &&
      !watched &&
      episodesTotal > 0 &&
      episodesWatched > 0 &&
      episodesWatched < episodesTotal;

  /// La part des épisodes terminés, de 0 à 1.
  double get episodesFraction =>
      episodesTotal <= 0 ? 0 : (episodesWatched / episodesTotal).clamp(0.0, 1.0);

  /// « S2 E5 » : l'épisode à regarder ensuite ; null quand le serveur ne le
  /// nomme pas (épisode sans numéro).
  String? get nextEpisodeCode => nextEpisodeSeason > 0 && nextEpisodeNumber > 0
      ? tr('S{0} E{1}', [nextEpisodeSeason, nextEpisodeNumber])
      : null;

  /// Le serveur a ce titre : il s'ouvre sur sa fiche.
  bool get isOnServer => media != null;

  /// Le chemin TMDB de l'affiche (`/abc.jpg`), ce que le serveur accepte pour
  /// ranger un titre qu'il n'a pas ; null pour une autre adresse.
  String? get tmdbPosterPath => _tmdbPath(posterUrl);

  String? get year =>
      releaseDate.length >= 4 ? releaseDate.substring(0, 4) : null;

  factory WatchListItem.fromJson(Map<String, dynamic> json) {
    final media = json['media'];
    return WatchListItem(
      id: (json['id'] as num).toInt(),
      mediaType: WatchListMediaType.parse(json['media_type'] as String?),
      tmdbId: (json['tmdb_id'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
      posterUrl: json['poster_url'] as String? ?? '',
      releaseDate: json['release_date'] as String? ?? '',
      addedAt: DateTime.tryParse(json['added_at'] as String? ?? ''),
      mediaId: (json['media_id'] as num?)?.toInt() ?? 0,
      watched: json['watched'] as bool? ?? false,
      episodesWatched: (json['episodes_watched'] as num?)?.toInt() ?? 0,
      episodesTotal: (json['episodes_total'] as num?)?.toInt() ?? 0,
      nextEpisodeSeason: (json['next_episode_season'] as num?)?.toInt() ?? 0,
      nextEpisodeNumber: (json['next_episode_number'] as num?)?.toInt() ?? 0,
      sectionId: (json['section_id'] as num?)?.toInt() ?? 0,
      position: (json['position'] as num?)?.toInt() ?? 0,
      seasonNumber: (json['season_number'] as num?)?.toInt() ?? 0,
      media: media is Map
          ? HomeMediaItem.fromJson(Map<String, dynamic>.from(media))
          : null,
    );
  }

  /// Le même titre, rangé ailleurs : ce que l'écran montre en attendant que
  /// le serveur confirme.
  WatchListItem placed({required int sectionId, required int position}) =>
      WatchListItem(
        id: id,
        mediaType: mediaType,
        tmdbId: tmdbId,
        title: title,
        posterUrl: posterUrl,
        releaseDate: releaseDate,
        mediaId: mediaId,
        addedAt: addedAt,
        media: media,
        watched: watched,
        episodesWatched: episodesWatched,
        episodesTotal: episodesTotal,
        nextEpisodeSeason: nextEpisodeSeason,
        nextEpisodeNumber: nextEpisodeNumber,
        sectionId: sectionId,
        position: position,
        seasonNumber: seasonNumber,
      );

  /// Le titre tel que le catalogue des demandes l'ouvre, pour ce que le
  /// serveur n'a pas.
  RequestMediaItem toRequestItem() => RequestMediaItem(
        id: tmdbId,
        mediaType: mediaType == WatchListMediaType.show
            ? RequestMediaType.tv
            : RequestMediaType.movie,
        title: title,
        overview: '',
        posterPath: _tmdbPath(posterUrl),
        backdropPath: null,
        releaseDate: releaseDate.isEmpty ? null : releaseDate,
        rating: 0,
        status: RequestMediaStatus.unknown,
      );

  /// Le chemin TMDB d'une affiche (`/abc.jpg`), que [RequestMediaItem]
  /// recompose ; null pour une autre adresse.
  static String? _tmdbPath(String url) {
    final marker = url.indexOf('/t/p/');
    if (marker < 0) return null;
    final slash = url.indexOf('/', marker + 5);
    return slash < 0 ? null : url.substring(slash);
  }
}

/// Une catégorie d'une liste (« Phase 1 »), dans l'ordre que ses auteurs ont
/// choisi : la plus petite [position] en tête.
class WatchListSection {
  const WatchListSection({
    required this.id,
    required this.name,
    this.position = 0,
  });

  final int id;
  final String name;
  final int position;

  factory WatchListSection.fromJson(Map<String, dynamic> json) =>
      WatchListSection(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String? ?? '',
        position: (json['position'] as num?)?.toInt() ?? 0,
      );
}

/// Une liste et son contenu, du plus récent ajout au plus ancien, avec ses
/// catégories dans leur ordre et les comptes invités à la remplir.
class WatchListDetail {
  const WatchListDetail({
    required this.list,
    required this.items,
    this.sections = const [],
    this.members = const [],
  });

  final WatchList list;
  final List<WatchListItem> items;
  final List<WatchListSection> sections;
  final List<WatchListMember> members;

  WatchListDetail copyWith({
    WatchList? list,
    List<WatchListItem>? items,
    List<WatchListSection>? sections,
    List<WatchListMember>? members,
  }) =>
      WatchListDetail(
        list: list ?? this.list,
        items: items ?? this.items,
        sections: sections ?? this.sections,
        members: members ?? this.members,
      );

  factory WatchListDetail.fromJson(Map<String, dynamic> json) =>
      WatchListDetail(
        list: WatchList.fromJson(json),
        items: (json['items'] as List<dynamic>? ?? const [])
            .map((e) =>
                WatchListItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        sections: (json['sections'] as List<dynamic>? ?? const [])
            .map((e) =>
                WatchListSection.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        members: (json['members'] as List<dynamic>? ?? const [])
            .map((e) =>
                WatchListMember.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// Les listes du compte, « À regarder plus tard » en tête, et celles que les
/// autres comptes partagent.
class WatchListsOverview {
  const WatchListsOverview({required this.mine, required this.shared});

  static const empty = WatchListsOverview(mine: [], shared: []);

  final List<WatchList> mine;
  final List<WatchList> shared;

  factory WatchListsOverview.fromJson(Map<String, dynamic> json) {
    List<WatchList> read(String key) =>
        (json[key] as List<dynamic>? ?? const [])
            .map((e) => WatchList.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
    return WatchListsOverview(mine: read('mine'), shared: read('shared'));
  }
}

/// Un titre qu'on peut ranger dans une liste : une fiche du serveur, ou un
/// titre du catalogue que le serveur n'a peut-être pas.
class ListableTitle {
  const ListableTitle._({
    required this.title,
    this.mediaId = 0,
    this.tmdbId = 0,
    this.mediaType = WatchListMediaType.movie,
    this.posterPath,
    this.releaseDate,
    this.seasonNumber = 0,
  });

  /// Un film ou une série du serveur.
  factory ListableTitle.server(Media media) => ListableTitle._(
        title: media.title,
        mediaId: media.id,
        mediaType: media.type == MediaType.show
            ? WatchListMediaType.show
            : WatchListMediaType.movie,
      );

  /// Un titre du catalogue des demandes.
  factory ListableTitle.catalog(RequestMediaItem item) => ListableTitle._(
        title: item.title,
        tmdbId: item.id,
        mediaType: item.mediaType == RequestMediaType.tv
            ? WatchListMediaType.show
            : WatchListMediaType.movie,
        posterPath: item.posterPath,
        releaseDate: item.releaseDate,
      );

  /// Le titre d'un élément déjà rangé : pour le copier dans une autre liste,
  /// ou le remettre dans celle d'où on vient de le retirer.
  factory ListableTitle.fromItem(WatchListItem item) => ListableTitle._(
        title: item.title,
        mediaId: item.mediaId,
        tmdbId: item.tmdbId,
        mediaType: item.mediaType,
        posterPath: item.tmdbPosterPath,
        releaseDate: item.releaseDate,
        seasonNumber: item.seasonNumber,
      );

  /// Un titre que l'assistant de liste propose : celui du serveur quand il
  /// l'a ([mediaId]), sinon celui du catalogue.
  factory ListableTitle.proposed({
    required String title,
    required WatchListMediaType mediaType,
    int mediaId = 0,
    int tmdbId = 0,
    String? posterPath,
    String? releaseDate,
    int seasonNumber = 0,
  }) =>
      ListableTitle._(
        title: title,
        mediaId: mediaId,
        tmdbId: tmdbId,
        mediaType: mediaType,
        posterPath: posterPath,
        releaseDate: releaseDate,
        seasonNumber: seasonNumber,
      );

  /// Une seule saison de cette série. Une série du serveur se range par sa
  /// fiche même pour une saison qu'il n'a pas : le serveur dit lui-même, à la
  /// lecture de la liste, si cette saison est là.
  ListableTitle season(int number) => ListableTitle._(
        title: title,
        mediaId: mediaId,
        tmdbId: tmdbId,
        mediaType: mediaType,
        posterPath: posterPath,
        releaseDate: releaseDate,
        seasonNumber: number,
      );

  final String title;
  final int mediaId;
  final int tmdbId;
  final WatchListMediaType mediaType;
  final String? posterPath;
  final String? releaseDate;

  /// Une seule saison de la série ; 0, le titre entier.
  final int seasonNumber;

  bool get isOnServer => mediaId > 0;

  /// Le corps de `POST /api/lists/:id/items`.
  Map<String, dynamic> toJson() => {
        if (isOnServer)
          'media_id': mediaId
        else ...{
          'tmdb_id': tmdbId,
          'media_type': mediaType.wire,
          'title': title,
          if (posterPath != null && posterPath!.isNotEmpty)
            'poster_path': posterPath,
          if (releaseDate != null && releaseDate!.isNotEmpty)
            'release_date': releaseDate,
        },
        if (seasonNumber > 0) 'season_number': seasonNumber,
      };

  /// La question de `GET /api/lists` : dans quelles listes est ce titre.
  Map<String, dynamic> get probe => isOnServer
      ? {'media_id': mediaId}
      : {'tmdb_id': tmdbId, 'media_type': mediaType.wire};
}

/// Une saison d'une série qu'on peut ranger seule dans une liste
/// (`GET /api/list-seasons`).
class WatchListSeason {
  const WatchListSeason({
    required this.number,
    required this.name,
    this.episodeCount = 0,
    this.airDate = '',
    this.onServer = false,
  });

  final int number;
  final String name;
  final int episodeCount;
  final String airDate;

  /// Le serveur a au moins un épisode de cette saison.
  final bool onServer;

  String? get year => airDate.length >= 4 ? airDate.substring(0, 4) : null;

  factory WatchListSeason.fromJson(Map<String, dynamic> json) =>
      WatchListSeason(
        number: (json['season_number'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
        episodeCount: (json['episode_count'] as num?)?.toInt() ?? 0,
        airDate: json['air_date'] as String? ?? '',
        onServer: json['on_server'] as bool? ?? false,
      );

  static List<WatchListSeason> listFromJson(Map<String, dynamic> json) => [
        for (final season in json['seasons'] as List<dynamic>? ?? const [])
          WatchListSeason.fromJson(Map<String, dynamic>.from(season as Map)),
      ].where((season) => season.number > 0).toList();
}
