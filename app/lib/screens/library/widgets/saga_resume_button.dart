import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../navigation/playback_launcher.dart';
import '../../../providers/home_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../theme/app_icons.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';

/// Lance le film où l'on en est dans la saga : celui qui est commencé, sinon
/// le suivant.
class SagaResumeButton extends StatelessWidget {
  const SagaResumeButton({super.key, required this.film});

  final HomeMediaItem film;

  Future<void> _play(BuildContext context) async {
    final home = context.read<HomeProvider>();
    final library = context.read<LibraryProvider>();
    await PlaybackLauncher.play(context, film);
    // Au retour du lecteur, le parcours a pu avancer d'un film.
    unawaited(home.loadHome(silent: true));
    unawaited(library.refreshCatalogSilently());
  }

  @override
  Widget build(BuildContext context) {
    final title = film.media.title;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: OnyxCapsuleButton(
        label: film.percentWatched > 0
            ? tr('Reprendre {0}', [title])
            : tr('Regarder {0}', [title]),
        icon: AppIcons.play,
        primary: true,
        onPressed: () => _play(context),
      ),
    );
  }
}
