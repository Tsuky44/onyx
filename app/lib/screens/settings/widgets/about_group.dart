import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../services/client_identity.dart';
import '../../../services/notices/notices.dart';
import '../../../utils/external_url.dart';
import '../legal_document_screen.dart';
import 'settings_ui.dart';

/// « À propos » : la version, puis tout ce qu'un magasin d'applications exige
/// de trouver dans l'app elle-même — politique de confidentialité, conditions,
/// licences des composants libres, attribution TMDB et rappel de qui répond du
/// contenu (ADR-0046), plus les raccourcis communautaires et le diagnostic
/// anonymisé pour faciliter les retours bêta.
class AboutGroup extends StatelessWidget {
  const AboutGroup({super.key, this.showIdentity = true});

  /// Faux quand la page nomme déjà l'appareil et sa version au-dessus
  /// (`DeviceSummaryCard`) : la carte ne les répète pas.
  final bool showIdentity;

  static const String discordUrl = 'https://discord.gg/27e498duuy';
  static const String issuesUrl =
      'https://github.com/Tsuky44/onyx/issues/new/choose';

  /// La formule imposée par les conditions de l'API TMDB, mot pour mot.
  static const String tmdbAttribution =
      'Ce produit utilise l’API TMDB mais n’est ni approuvé ni certifié '
      'par TMDB.';

  static const String responsibility =
      'Onyx ne fournit, n’héberge et ne vend aucun contenu. Vous êtes '
      'responsable de votre serveur, de vos fichiers et des droits '
      'associés.';

  /// Fiche technique minimale à joindre à un rapport de bug : aucune adresse
  /// de serveur, aucun jeton ni nom d'appareil personnel (Règle 6).
  static String diagnosticSummary(BuildContext context) {
    final version =
        ClientIdentity.version.isEmpty ? 'dev' : ClientIdentity.version;
    final locale = Localizations.maybeLocaleOf(context)?.toLanguageTag() ?? '';
    return [
      'Onyx: $version',
      'Platform: ${ClientIdentity.platform}',
      if (locale.isNotEmpty) 'Locale: $locale',
    ].join('\n');
  }

  void _open(BuildContext context, LegalDocument document) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => LegalDocumentScreen(document: document),
    ));
  }

  Future<void> _copyDiagnostic(BuildContext context) async {
    final summary = diagnosticSummary(context);
    await Clipboard.setData(ClipboardData(text: summary));
    if (!context.mounted) return;
    Notices.confirm(
      tr('Diagnostic copié (aucune adresse ni identifiant inclus).'),
    );
  }

  Future<void> _openLink(BuildContext context, String url) async {
    final opened = await openExternalUrl(url);
    if (opened || !context.mounted) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    Notices.confirm(tr('Lien copié : {0}', [url]));
  }

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      icon: Icons.info_outline_rounded,
      title: tr('À propos'),
      footer: '${tr(responsibility)}\n${tr(tmdbAttribution)}',
      children: [
        if (showIdentity) ...[
          SettingsTile(
            title: tr('Onyx {0}', [ClientIdentity.version]),
            subtitle: ClientIdentity.platform,
            showChevron: false,
          ),
          SettingsTile(
            icon: Icons.badge_outlined,
            title: ClientIdentity.deviceName,
            subtitle:
                tr('Le nom sous lequel cet appareil apparaît dans la liste '
                    'des appareils connectés.'),
            showChevron: false,
          ),
        ],
        SettingsTile(
          icon: Icons.copy_rounded,
          title: tr('Copier le diagnostic'),
          subtitle: tr('Version et plateforme à coller dans un rapport de bug'),
          onTap: () => _copyDiagnostic(context),
        ),
        SettingsTile(
          icon: Icons.forum_outlined,
          title: tr('Rejoindre le Discord'),
          subtitle: tr('Aide, retours bêta et accès testeurs'),
          onTap: () => _openLink(context, discordUrl),
        ),
        SettingsTile(
          icon: Icons.bug_report_outlined,
          title: tr('Signaler un bug'),
          subtitle: tr('Ouvrir une issue sur GitHub'),
          onTap: () => _openLink(context, issuesUrl),
        ),
        SettingsTile(
          icon: Icons.privacy_tip_outlined,
          title: LegalDocument.privacy.title,
          onTap: () => _open(context, LegalDocument.privacy),
        ),
        SettingsTile(
          icon: Icons.gavel_rounded,
          title: LegalDocument.terms.title,
          onTap: () => _open(context, LegalDocument.terms),
        ),
        SettingsTile(
          icon: Icons.code_rounded,
          title: tr('Licences open source'),
          subtitle: tr('mpv, FFmpeg, AetherEngine, Flutter et les autres'),
          onTap: () => showLicensePage(
            context: context,
            applicationName: 'Onyx',
            applicationVersion: ClientIdentity.version,
          ),
        ),
      ],
    );
  }
}
