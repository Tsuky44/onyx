import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../models/remote_state.dart';
import '../../services/remote_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';

/// La question que le lecteur de la télé affiche, reflétée en carte sur la
/// télécommande : on y répond d'ici sans se lever.
class TvRemotePromptCard extends StatefulWidget {
  const TvRemotePromptCard({
    super.key,
    required this.prompt,
    required this.seconds,
    required this.onAnswer,
    this.nextTitle,
    this.now,
  });

  final RemotePrompt prompt;

  /// Le temps qu'il restait à la question quand la télé l'a publiée.
  final int seconds;
  final String? nextTitle;
  final ValueChanged<bool> onAnswer;

  /// L'horloge, injectable pour les tests.
  final DateTime Function()? now;

  @override
  State<TvRemotePromptCard> createState() => _TvRemotePromptCardState();
}

class _TvRemotePromptCardState extends State<TvRemotePromptCard> {
  DateTime _now() => widget.now?.call() ?? DateTime.now();

  /// Le compte à rebours part de la première fois qu'on voit la question, et
  /// repart quand la télé en publie un autre.
  late DateTime _seen = _now();

  @override
  void didUpdateWidget(TvRemotePromptCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seconds != widget.seconds) _seen = _now();
  }

  int get _left {
    final left = widget.seconds - _now().difference(_seen).inSeconds;
    return left < 0 ? 0 : left;
  }

  @override
  Widget build(BuildContext context) {
    final (title, detail, yes, no) = switch (widget.prompt) {
      RemotePrompt.stillWatching => (
          tr('Vous regardez encore ?'),
          null,
          tr('Continuer'),
          tr('Arrêter la lecture'),
        ),
      RemotePrompt.nextUp => (
          widget.nextTitle == null || widget.nextTitle!.isEmpty
              ? tr('Épisode suivant')
              : tr('{0} · {1}', [tr('Épisode suivant'), widget.nextTitle]),
          widget.seconds > 0 ? tr('Lecture dans {0} s', [_left]) : null,
          tr('Lancer'),
          tr('Annuler'),
        ),
      RemotePrompt.languageGap => (
          tr('L’épisode suivant n’est pas dans la langue écoutée.'),
          null,
          tr('Continuer'),
          tr('Attendre'),
        ),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: AppType.callout)),
              if (detail != null) ...[
                const SizedBox(height: 4),
                Text(detail,
                    style: const TextStyle(color: AppColors.textSecondary)),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                      onPressed: () => widget.onAnswer(false), child: Text(no)),
                  const SizedBox(width: 8),
                  FilledButton(
                      onPressed: () => widget.onAnswer(true), child: Text(yes)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La feuille « Audio et sous-titres » : les pistes que la télé propose,
/// cochées comme elle les a choisies. Un choix part tout de suite et ferme la
/// feuille.
Future<void> showTvRemoteTracks(
  BuildContext context, {
  required RemoteSession session,
  required void Function(RemoteAction action, String track) choose,
}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surfaceElevated,
      builder: (sheet) => ListenableBuilder(
        listenable: session,
        builder: (sheet, _) {
          final state = session.state;
          final audio = state?.audio ?? const <RemoteTrack>[];
          final subtitles = state?.subtitles ?? const <RemoteTrack>[];
          void pick(RemoteAction action, String track) {
            Navigator.of(sheet).pop();
            choose(action, track);
          }

          return ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                if (audio.isNotEmpty) ...[
                  _Header(tr('Audio')),
                  for (final track in audio)
                    _TrackTile(
                      label: track.label,
                      selected: track.selected,
                      onTap: () => pick(RemoteAction.setAudio, track.id),
                    ),
                ],
                _Header(tr('Sous-titres')),
                _TrackTile(
                  label: tr('Désactivés'),
                  selected: !subtitles.any((t) => t.selected),
                  onTap: () => pick(RemoteAction.setSubtitle, ''),
                ),
                for (final track in subtitles)
                  _TrackTile(
                    label: track.label,
                    selected: track.selected,
                    onTap: () => pick(RemoteAction.setSubtitle, track.id),
                  ),
              ],
            ),
          );
        },
      ),
    );

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: Text(text,
            style: const TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: AppType.footnote)),
      );
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        title: Text(label.isEmpty ? tr('Piste sans nom') : label),
        selected: selected,
        trailing: selected
            ? const Icon(AppIcons.check, color: AppColors.accent, size: 20)
            : null,
        onTap: onTap,
      );
}
