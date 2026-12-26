import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../widgets/settings_ui.dart';

/// Un serveur d'avant ces réglages.
class NoticeSettingsUnsupported extends StatelessWidget {
  const NoticeSettingsUnsupported({super.key});

  @override
  Widget build(BuildContext context) =>
      SettingsBanner(tr('Votre serveur est trop ancien pour ces réglages. Ils '
          'apparaîtront après sa mise à jour.'));
}

/// Les réglages n'ont pas pu être lus.
class NoticeSettingsFailure extends StatelessWidget {
  const NoticeSettingsFailure({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object error;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsBanner(
            settingsErrorText(
                error, tr('Impossible de lire les réglages de notifications.')),
            tone: BannerTone.error,
          ),
          SettingsGroup(children: [
            SettingsTile(
              icon: Icons.refresh_rounded,
              title: tr('Réessayer'),
              showChevron: false,
              onTap: onRetry,
            ),
          ]),
        ],
      );
}
