import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/tr.dart';
import '../services/tizen_host.dart';
import '../theme/app_colors.dart';
import 'tv_ui_scale.dart';

/// Boîte de confirmation de sortie demandée par la QA du Samsung TV Store.
///
/// Sur Samsung Tizen, appuyer sur la touche Retour (`10009`) depuis l'écran
/// racine ne doit ni quitter silencieusement ni rester sans effet : la QA
/// exige une confirmation explicite avant d'appeler
/// `tizen.application.getCurrentApplication().exit()`.
abstract final class TizenExitDialog {
  static bool _isOpen = false;

  /// Vrai tant que la boîte de sortie est affichée.
  static bool get isOpen => _isOpen;

  /// Ouvre la confirmation une seule fois à la fois.
  ///
  /// Retourne `true` si le dialogue vient d'être ouvert ou l'était déjà.
  static bool show(
    BuildContext context, {
    VoidCallback? onConfirmExit,
  }) {
    if (_isOpen) return true;
    _isOpen = true;
    final confirm = onConfirmExit ?? TizenHost.exitApp;
    unawaited(
      showDialog<void>(
        context: context,
        // Une boîte ne passe pas par la transition des pages, qui pose
        // [TvUiScale] : elle s'affichait aux deux tiers de sa taille.
        builder: (dialogContext) => TvUiScale(
            child: AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(
            tr('Quitter Onyx ?'),
            style: const TextStyle(color: AppColors.textPrimary),
          ),
          content: Text(
            tr('Voulez-vous fermer l’application ?'),
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('Annuler')),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                confirm();
              },
              child: Text(tr('Quitter')),
            ),
          ],
        )),
      ).whenComplete(() {
        _isOpen = false;
      }),
    );
    return true;
  }

  @visibleForTesting
  static void resetForTest() {
    _isOpen = false;
  }
}
