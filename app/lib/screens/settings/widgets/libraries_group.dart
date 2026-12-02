import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../providers/library_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import 'library_editor_dialog.dart';
import 'settings_ui.dart';

/// Les bibliothèques du serveur, pour qui l'administre (manage_settings) :
/// en ajouter autant qu'on veut, les renommer, changer leur dossier, les
/// retirer. Voir ADR-0058.
class LibrariesGroup extends StatefulWidget {
  const LibrariesGroup({super.key});

  @override
  State<LibrariesGroup> createState() => _LibrariesGroupState();
}

class _LibrariesGroupState extends State<LibrariesGroup> {
  @override
  void initState() {
    super.initState();
    // La coquille tient déjà cette liste ; on la relit pour qu'elle soit celle
    // du serveur à l'instant où on s'apprête à la changer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LibraryProvider>().loadLibraries();
    });
  }

  Future<void> _add() async {
    final provider = context.read<LibraryProvider>();
    final saved = await showNewLibraryEditor(context, provider);
    if (saved && mounted) {
      showSettingsSnack(
          context, tr('Bibliothèque ajoutée. Le serveur analyse son dossier.'));
    }
  }

  Future<void> _edit(MediaLibrary library) async {
    final provider = context.read<LibraryProvider>();
    final saved = await showLibraryEditor(
      context,
      library: library,
      onSubmit: (draft) =>
          provider.updateLibrary(library, name: draft.name, path: draft.path),
      browse: (path) => provider.apiClient.browseFolders(path: path),
    );
    if (saved && mounted) {
      showSettingsSnack(context, tr('Bibliothèque enregistrée.'));
    }
  }

  Future<void> _delete(MediaLibrary library) async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Supprimer « {0} » ?', [library.name]),
      message: tr('Ses titres quittent le catalogue, avec leur progression de '
          'lecture. Les fichiers restent sur le disque du serveur.'),
      confirmLabel: tr('Supprimer'),
    );
    if (!confirmed || !mounted) return;
    try {
      await context.read<LibraryProvider>().deleteLibrary(library);
      if (mounted) {
        showSettingsSnack(context, tr('Bibliothèque supprimée.'));
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Échec de la suppression.')),
            error: true);
      }
    }
  }

  /// La largeur sous laquelle les tuiles n'en valent plus la peine.
  static const double _tilesFrom = 520;

  /// Des tuiles d'au moins 200 px, autant qu'il en tient sur la ligne.
  static double _tileWidth(double available) {
    final columns = (available / 210).floor().clamp(1, 6);
    return (available - 10 * (columns - 1)) / columns;
  }

  static IconData _iconOf(MediaLibrary library) => switch (library.kind) {
        LibraryKind.movies => Icons.movie_outlined,
        LibraryKind.shows => Icons.tv_rounded,
        LibraryKind.other => Icons.folder_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LibraryProvider>();
    final libraries = provider.libraries;
    // Un serveur d'avant les bibliothèques n'a que ses deux listes : rien à
    // renommer ni à ajouter tant qu'il n'est pas mis à jour.
    final legacy = libraries.any((library) => library.isLegacy);

    return SettingsGroup(
      title: tr('Bibliothèques'),
      footer: legacy
          ? null
          : tr('Une bibliothèque, c’est un dossier du serveur et le nom que '
              'vous lui donnez. Ajoutez-en autant que vous voulez.'),
      trailing: legacy
          ? null
          : TextButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(tr('Ajouter')),
            ),
      padded: !provider.librariesLoaded || legacy,
      children: [
        if (!provider.librariesLoaded)
          const SettingsLoading()
        else if (legacy)
          SettingsBanner(
            tr('Ce serveur est trop ancien pour cette fonction. Mettez-le à jour.'),
            tone: BannerTone.info,
          )
        else if (libraries.isEmpty)
          SettingsEmptyNote(
            tr('Aucune bibliothèque. Ajoutez un dossier du serveur pour '
                'commencer.'),
          )
        else
          LayoutBuilder(builder: (context, constraints) {
            // Sur un écran de bureau, une tuile par dossier, côte à côte :
            // on voit d'un coup d'œil ce que le serveur présente. À la
            // télécommande et sur un téléphone, les lignes de toujours.
            final tiles =
                !TvScope.of(context) && constraints.maxWidth >= _tilesFrom;
            if (!tiles) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final library in libraries)
                    SettingsTile(
                      icon: _iconOf(library),
                      title: library.name,
                      subtitle: library.path ?? '',
                      onTap: () => _edit(library),
                      showChevron: false,
                      trailing: IconButton(
                        tooltip: tr('Supprimer « {0} »', [library.name]),
                        onPressed: () => _delete(library),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                    ),
                ],
              );
            }
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final library in libraries)
                    _LibraryTile(
                      width: _tileWidth(constraints.maxWidth - 24),
                      icon: _iconOf(library),
                      name: library.name,
                      path: library.path ?? '',
                      onEdit: () => _edit(library),
                      onDelete: () => _delete(library),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

/// Une bibliothèque en tuile : son nom, son dossier, et de quoi la modifier
/// ou la retirer.
class _LibraryTile extends StatelessWidget {
  const _LibraryTile({
    required this.width,
    required this.icon,
    required this.name,
    required this.path,
    required this.onEdit,
    required this.onDelete,
  });

  final double width;
  final IconData icon;
  final String name;
  final String path;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 20, color: AppColors.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Supprimer « {0} »', [name]),
                      onPressed: onDelete,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
