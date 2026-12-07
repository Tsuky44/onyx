import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../tv/nav/tv_entry_focus.dart';
import '../../tv/tv_focus_caption.dart';
import '../../utils/responsive.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../l10n/tr.dart';
import '../../services/remote_session.dart';
import 'detail_hero.dart';
import 'remote_device_info.dart';

/// Le libellé du bouton principal d'une fiche.
///
/// Deux verbes seulement — « Lecture » pour commencer, « Reprendre » pour
/// continuer — là où les fiches en avaient trois, en capitales (« LECTURE »,
/// « REPRENDRE », « REGARDER ») pour le même geste. Sur une série, le bouton
/// nomme l'épisode qu'il lance : sans ça, on ne savait pas si « Reprendre »
/// menait à S2 E4 ou à S3 E1.
///
/// [seasonOverride] est la saison telle que la fiche l'affiche, quand elle
/// diffère de celle que porte l'épisode (voir [Media.seasonEpisodeCodeWith]).
String detailPlayLabel({
  required bool resuming,
  Media? episode,
  int? seasonOverride,
}) {
  final verb = resuming ? tr('Reprendre') : tr('Lecture');
  final code = episodeShortCode(episode, seasonOverride: seasonOverride);
  return code == null ? verb : '$verb $code';
}

/// Le numéro d'un épisode tel que les boutons de lecture l'écrivent :
/// « S2 E4 », ou « E4 » sans saison. Nul sans numéro d'épisode.
///
/// La fiche et le bandeau d'accueil (ADR-0154) disent ainsi le même épisode
/// de la même façon.
String? episodeShortCode(Media? episode, {int? seasonOverride}) {
  if (episode == null) return null;
  final number = episode.effectiveEpisodeNumber;
  if (number == null || number <= 0) return null;
  final season = (seasonOverride != null && seasonOverride > 0)
      ? seasonOverride
      : episode.effectiveSeasonNumber;
  return season != null && season > 0 ? 'S$season E$number' : 'E$number';
}

/// La rangée d'actions d'une fiche film ou série : la pastille de lecture, où
/// l'on en est, puis les boutons ronds, au dessin de ceux des demandes.
///
/// Sur téléphone, la rangée d'une fiche film faisait près de 600 px pour 328
/// de place et débordait. Le bouton de lecture y prend désormais toute la
/// largeur, seul sur sa ligne, et les actions secondaires passent en icônes
/// sur la ligne d'après. Au-delà, tout tient dans un [Wrap] : entre 600 et
/// 900 px l'affiche occupe déjà la gauche de l'en-tête.
class DetailActions extends StatefulWidget {
  final String playLabel;

  /// Null quand il n'y a rien à lire : le bouton n'est alors pas affiché.
  final VoidCallback? onPlay;

  /// La télécommande arrive sur Lecture : sur une fiche ouverte depuis le
  /// canapé, il n'y a qu'une chose qu'on est venu faire.
  final bool autofocusPlay;

  /// Avancement entre 0 et 1, ou null quand rien n'est commencé.
  final double? progress;

  /// Ce que [progress] veut dire, en mots : « 1h 15min restantes ».
  final String? progressLabel;

  /// Les actions secondaires. Sur téléphone, en icônes seulement.
  final List<Widget> secondary;

  const DetailActions({
    super.key,
    required this.playLabel,
    required this.onPlay,
    this.autofocusPlay = false,
    this.progress,
    this.progressLabel,
    this.secondary = const [],
    this.followsTv = true,
  });

  /// Le bouton lance sur la télé pilotée quand il y en a une
  /// ([RemoteSession]) : il le dit, avec l'icône télé et son nom
  /// (docs/telecommande-telephone.md, 5.6). Faux pour une lecture qui reste
  /// toujours ici (un lien partagé).
  final bool followsTv;

  /// Les actions secondaires en disques de verre de 44 px, tous identiques :
  /// un bouton « Marquer vu » souligné à côté de trois icônes nues se lisait
  /// comme quatre composants de quatre bibliothèques différentes.
  static final ButtonStyle secondaryStyle = AppTheme.focusRinged(
    IconButton.styleFrom(
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      foregroundColor: AppColors.textPrimary,
      hoverColor: Colors.white.withValues(alpha: 0.14),
      highlightColor: Colors.white.withValues(alpha: 0.18),
      fixedSize: const Size(44, 44),
      minimumSize: const Size(44, 44),
      iconSize: 21,
      shape: const CircleBorder(),
    ),
  );

  @override
  State<DetailActions> createState() => _DetailActionsState();
}

class _DetailActionsState extends State<DetailActions> {
  /// Le nœud de la pastille de lecture : la télécommande y revient quand la
  /// pastille arrive après l'ouverture de la fiche ([TvEntryFocus]).
  final FocusNode _play = FocusNode(debugLabel: 'detail-play');

  @override
  void initState() {
    super.initState();
    if (widget.autofocusPlay && widget.onPlay != null) {
      TvEntryFocus.claim(_play);
    }
  }

  /// Sur une série, l'épisode à lire n'est connu qu'après le réseau : la
  /// pastille naît dans une fiche qui a déjà son focus, sur le bouton retour.
  @override
  void didUpdateWidget(DetailActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.autofocusPlay &&
        widget.onPlay != null &&
        oldWidget.onPlay == null) {
      TvEntryFocus.claim(_play);
    }
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    final playLabel = widget.playLabel;
    final onPlay = widget.onPlay;
    final progress = widget.progress;
    final progressLabel = widget.progressLabel;
    final secondary = widget.secondary;
    final compact = AppLayout.isCompact(context);
    final session = widget.followsTv ? RemoteSession.instance : null;
    final play = onPlay == null
        ? null
        : ListenableBuilder(
            listenable: session ?? Listenable.merge(const []),
            builder: (context, _) {
              final tv = session?.device;
              return HeroPill(
                label: tv == null
                    ? playLabel
                    : tr('{0} · {1}', [playLabel, remoteDeviceName(tv)]),
                icon: tv == null ? AppIcons.play : remoteDeviceIcon(tv),
                style: HeroPillStyle.primary,
                autofocus: widget.autofocusPlay,
                focusNode: _play,
                onPressed: onPlay,
              );
            },
          );
    final progressLine = progress == null
        ? null
        : _ProgressLine(value: progress, label: progressLabel);
    final style = IconButtonThemeData(
        style: heroRoundButtonStyle(context, DetailActions.secondaryStyle));

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (play != null) play,
          if (progressLine != null) ...[
            const SizedBox(height: 12),
            progressLine,
          ],
          if (secondary.isNotEmpty) ...[
            const SizedBox(height: 14),
            IconButtonTheme(
              data: style,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: secondary,
              ),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TvFocusCaption(
          child: IconButtonTheme(
            data: style,
            child: Wrap(
              spacing: 14,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [if (play != null) play, ...secondary],
            ),
          ),
        ),
        if (progressLine != null) ...[
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: progressLine,
          ),
        ],
      ],
    );
  }
}

class _ProgressLine extends StatelessWidget {
  final double value;
  final String? label;

  const _ProgressLine({required this.value, required this.label});

  static const double _height = 4;
  static const Radius _cap = Radius.circular(_height / 2);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: const BorderRadius.all(_cap),
            child: SizedBox(
              height: _height,
              child: Stack(
                children: [
                  // Sur le fond de la page et non sur une affiche : le rail de
                  // [ProgressPill], noir, y disparaîtrait avec la longueur
                  // totale qu'il sert à montrer.
                  Positioned.fill(
                    child:
                        ColoredBox(color: Colors.white.withValues(alpha: 0.14)),
                  ),
                  FractionallySizedBox(
                    widthFactor: value.clamp(0.02, 1.0),
                    heightFactor: 1,
                    child: const ColoredBox(color: AppColors.progress),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (label != null) ...[
          const SizedBox(width: 12),
          Text(
            label!,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.subhead),
          ),
        ],
      ],
    );
  }
}
