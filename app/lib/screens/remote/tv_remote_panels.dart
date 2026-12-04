import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../theme/app_colors.dart';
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
