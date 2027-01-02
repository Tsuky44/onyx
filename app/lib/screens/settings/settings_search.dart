import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../tv/tv_mode.dart';
import '../../tv/tv_navigation_sound.dart';
import '../../utils/app_platform.dart';
import '../../utils/store_build.dart';
import '../../widgets/global/resume_preview/hover_preview_preference.dart';
import 'settings_categories.dart';
import 'settings_sections.dart';

/// Un réglage qu'on peut chercher : son nom, la page où il se trouve et des
/// mots que l'on tape sans connaître son libellé exact.
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.section,
    required this.title,
    required this.category,
    required this.icon,
    this.group,
    this.keywords = '',
  });

  /// La page à ouvrir (voir [SettingsCategory.opens]).
  final String section;
  final String title;
  final String category;
  final IconData icon;

  /// Le groupe de la page qui porte le réglage, quand il en a un.
  final String? group;

  /// Synonymes français et anglais, séparés par des espaces. Volontairement
  /// hors de `tr` : ils ne s'affichent jamais, ils servent à retrouver.
  final String keywords;

  /// Où le réglage se trouve, sous son titre dans les résultats.
  String get path => group == null ? category : '$category · $group';

  String get _haystack => _fold('$title $group $category $keywords');
  String get _titleFold => _fold(title);
}

/// Les entrées de [index] qui correspondent à [query], les titres qui la
/// contiennent d'abord. Tous les mots tapés doivent se retrouver, dans
/// n'importe quel ordre, sans tenir compte des accents ni de la casse.
List<SettingsSearchEntry> searchSettings(
  List<SettingsSearchEntry> index,
  String query,
) {
  final words = _fold(query).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];

  final inTitle = <SettingsSearchEntry>[];
  final elsewhere = <SettingsSearchEntry>[];
  for (final entry in index) {
    final haystack = entry._haystack;
    if (!words.every(haystack.contains)) continue;
    final title = entry._titleFold;
    (words.every(title.contains) ? inTitle : elsewhere).add(entry);
  }
  return [...inTitle, ...elsewhere];
}

const _accents = {
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ç': 'c',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'î': 'i',
  'ï': 'i',
  'ô': 'o',
  'ö': 'o',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ÿ': 'y',
  'œ': 'oe',
  '’': "'",
};

String _fold(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    out.write(_accents[char] ?? char);
  }
  return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Tout ce que la recherche sait trouver pour ce compte, sur cet appareil.
///
/// Les catégories et leurs pages y sont d'office. Les réglages sont listés à
/// la main, parce qu'une page est un widget et non une donnée : ce qu'une page
/// ne dessine pas (un droit, une plateforme) n'est pas proposé non plus, avec
/// les mêmes conditions que la page. `settings_search_test.dart` garde chaque
/// entrée rattachée à une page qui existe.
List<SettingsSearchEntry> buildSettingsSearchIndex(
  List<SettingsCategory> categories,
  Permissions p,
) {
  final entries = <SettingsSearchEntry>[];

  for (final category in categories) {
    entries.add(SettingsSearchEntry(
      section: category.id,
      title: category.label,
      category: category.label,
      icon: category.icon,
      keywords: category.hint,
    ));
    for (final section in category.sections) {
      if (section.label == category.label) continue;
      entries.add(SettingsSearchEntry(
        section: section.id,
        title: section.label,
        category: category.label,
        icon: category.icon,
      ));
    }
    for (final anchor in category.anchors.entries) {
      entries.add(SettingsSearchEntry(
        section: anchor.key,
        title: anchor.value,
        category: category.label,
        icon: category.icon,
      ));
    }
  }

  for (final setting in _settings(p)) {
    final category = categories.where((c) => c.opens(setting.section));
    if (category.isEmpty) continue;
    final owner = category.first;
    entries.add(SettingsSearchEntry(
      section: setting.section,
      title: setting.title,
      category: owner.label,
      icon: owner.icon,
      group: setting.group,
      keywords: setting.keywords,
    ));
  }
  return entries;
}

typedef _Setting = ({
  String section,
  String group,
  String title,
  String keywords,
});

_Setting _s(String section, String group, String title,
        [String keywords = '']) =>
    (section: section, group: group, title: title, keywords: keywords);

List<_Setting> _settings(Permissions p) {
  final isTv = TvMode.isTv;
  final hasDownloads = !AppPlatform.isWeb && !AppPlatform.isTvOS;
  return [
    // — Mon compte
    _s(SettingsSections.account, tr('Mon compte'), tr('Modifier le profil'),
        'avatar image photo nom pseudo renommer username profil'),
    _s(SettingsSections.account, tr('Mon compte'), tr('Code du profil'),
        'pin code verrou enfant qui regarde lock'),
    _s(SettingsSections.account, tr('Sécurité'), tr('Changer mon mot de passe'),
        'password mdp secret'),
    _s(
        SettingsSections.account,
        tr('Sécurité'),
        tr('Validation en deux étapes'),
        'otp 2fa totp authentification code secours backup'),
    _s(SettingsSections.account, tr('Ce que je peux faire'),
        tr('Ce que je peux faire'), 'droits permissions role administrateur'),
    _s(SettingsSections.account, tr('Mes appareils connectés'),
        tr('Mes appareils connectés'), 'sessions devices deconnecter'),
    _s(SettingsSections.account, tr('Session'), tr('Se déconnecter'),
        'logout sign out deconnexion'),
    _s(SettingsSections.account, tr('Session'), tr('Supprimer mon compte'),
        'delete effacer'),

    // — Notifications : ce qu'on règle pour soi, puis les groupes
    _s(
        SettingsSections.account,
        tr('Mes notifications'),
        tr('Mes notifications'),
        'notifications alertes episodes series demandes idee soir cloche '
            'telephone recevoir push alerts bell phone'),
    _s(SettingsSections.account, tr('Mes notifications'), tr('Silence'),
        'nuit deranger heures notifications quiet hours night'),
    _s(SettingsSections.account, tr('Mon compte'), tr('Idées pour ce soir'),
        'idee soir accueil suggestion recommandation desactiver tonight ideas'),
    if (p.manageUsers)
      _s(
          SettingsSections.notifications,
          tr('Notifications'),
          tr('Groupes de notifications'),
          'notifications utilisateurs membres comptes defaut groups members'),
    if (p.manageUsers)
      _s(
          SettingsSections.notifications,
          tr('Notifications'),
          tr('Afficher le nom du serveur'),
          'notifications adresse domaine plusieurs serveurs server name'),

    // — Mes enfants, écartés plus haut quand le compte n'est pas un parent
    _s(SettingsSections.children, tr('Temps d’écran'), tr('Temps d’écran'),
        'limite duree jour semaine controle parental screen time parent kid'),
    _s(SettingsSections.children, tr('Limites'), tr('Coucher'),
        'heure nuit bedtime enfant parent kid'),
    _s(SettingsSections.children, tr('Mes enfants'), tr('Sélection seulement'),
        'age titres caches ajoutes controle parental kid parent'),

    // — Général
    if (!AppPlatform.isTvOS)
      _s(SettingsSections.device, tr('Affichage et langue'),
          tr('Mode télécommande'), 'tv television remote telecommande dpad'),
    _s(SettingsSections.device, tr('Affichage et langue'), tr('Mode léger'),
        'lite performance animations lent fluide'),
    if (TvNavigationSound.supported)
      _s(SettingsSections.device, tr('Son'), tr('Sons de navigation'),
          'son clic clics click sound bruit focus telecommande muet'),
    _s(
        SettingsSections.device,
        tr('Affichage et langue'),
        tr('Langue de l’interface'),
        'language francais english langue traduction'),
    _s(SettingsSections.device, tr('Aide'), tr('Revoir la présentation'),
        'tour tutoriel onboarding visite guide'),
    if (HoverPreviewPreference.supported && !isTv)
      _s(SettingsSections.device, tr('Affichage et langue'),
          tr('Aperçu au survol'), 'hover souris preview reprendre'),
    if (AppPlatform.isMobile && !isTv)
      _s(SettingsSections.account, tr('Ajouter un appareil'),
          tr('Connecter un appareil'), 'qr code scanner lier link tv'),
    if (!AppPlatform.isTvOS && !StoreBuild.enabled)
      _s(
          SettingsSections.account,
          tr('Ajouter un appareil'),
          tr('Installer Onyx sur un autre appareil'),
          'installeur applications download windows android'),
    if (!AppPlatform.isWeb)
      _s(SettingsSections.downloads, tr('Images'), tr('Cache des images'),
          'cache vider clear affiches espace'),
    _s(SettingsSections.device, tr('Aide'), tr('Journal'),
        'logs erreur debug diagnostic'),
    _s(SettingsSections.device, tr('À propos'), tr('Licences open source'),
        'licenses version mpv ffmpeg'),

    // — Lecture
    _s(SettingsSections.playback, tr('Audio et séries'),
        tr('Langue audio par défaut'), 'audio language piste vo vf'),
    if (!AppPlatform.isApple)
      _s(
          SettingsSections.playback,
          tr('Vidéo et réseau'),
          tr('Décodage matériel'),
          'hardware decoding gpu image noire verte codec'),
    if (AppPlatform.isAndroid)
      _s(SettingsSections.playback, tr('Vidéo et réseau'),
          tr('Adapter l’écran au film'), 'frame rate fps refresh saccades 24p'),
    _s(
        SettingsSections.playback,
        AppPlatform.isApple ? tr('Réseau') : tr('Vidéo et réseau'),
        tr('Qualité automatique'),
        'bitrate debit transcodage quality reseau'),
    _s(SettingsSections.playback, tr('Audio et séries'),
        tr('Passer le récap automatiquement'), 'skip recap resume'),
    _s(SettingsSections.playback, tr('Audio et séries'),
        tr('Passer l’intro automatiquement'), 'skip intro generique'),
    _s(
        SettingsSections.playback,
        tr('Vous regardez encore ?'),
        tr('Demander si vous regardez encore'),
        'still watching enchainement veille endormi'),

    // — Téléchargements
    if (hasDownloads) ...[
      _s(SettingsSections.downloads, tr('Épisodes suivants'),
          tr('Téléchargement automatique'), 'auto download offline hors ligne'),
      _s(SettingsSections.downloads, tr('Épisodes suivants'),
          tr('Épisodes d’avance'), 'prefetch suivant'),
      _s(SettingsSections.downloads, tr('Réseau'), tr('Sur un réseau limité'),
          'wifi cellulaire mobile data forfait'),
      _s(SettingsSections.downloads, tr('Téléchargements et stockage'),
          tr('Retirer les vus'), 'offline stockage espace supprimer'),
    ],

    // — Serveurs et partage
    _s(SettingsSections.servers, tr('Serveur actif'), tr('Serveur actif'),
        'server adresse url changer'),
    _s(SettingsSections.servers, tr('Mes serveurs'), tr('Mes serveurs'),
        'ajouter server comptes'),
    _s(SettingsSections.account, tr('Synchro Emby'),
        tr('Synchroniser maintenant'), 'emby progression sync'),
    _s(SettingsSections.account, tr('Synchro Emby'), tr('Gérer la liaison'),
        'emby unlink delier lier'),
    _s(SettingsSections.account, tr('Mes liens de partage'),
        tr('Gérer mes liens'), 'share partage coller paste lien recu'),

    // — Administration
    if (p.manageSettings) ...[
      _s(SettingsSections.library, tr('Bibliothèques'), tr('Bibliothèques'),
          'dossiers folders chemins ajouter supprimer'),
      _s(SettingsSections.integrations, tr('The Movie Database (TMDB)'),
          tr('Clé API TMDB'), 'tmdb api key cle metadata'),
      _s(SettingsSections.integrations, tr('Fanart.tv'),
          tr('Clé API Fanart.tv'), 'fanart api key cle logos fonds'),
      _s(
          SettingsSections.integrations,
          tr('Service de demandes'),
          tr('MediaHub, Overseerr ou Jellyseerr'),
          'mediahub overseerr jellyseerr seerr requests demandes api key cle '
          'radarr sonarr'),
      _s(SettingsSections.security, tr('Validation en deux étapes'),
          tr('Validation en deux étapes'), 'otp 2fa obligatoire politique'),
      _s(
          SettingsSections.server,
          tr('Idées pour ce soir'),
          tr('Proposer des idées pour ce soir'),
          'idee soir accueil suggestion desactiver tonight ideas'),
      _s(
          SettingsSections.serverLogs,
          tr('Journaux des lectures'),
          tr('Conserver les journaux des lectures'),
          'logs playback lectures erreurs debug'),
      _s(SettingsSections.serverLogs, tr('Journaux des lectures'),
          tr('Mesurer la lecture'), 'metrics mesures debit cadence decodeur'),
      _s(SettingsSections.announcement, tr('Message'),
          tr('Message aux utilisateurs'), 'annonce banniere publier'),
      _s(
          SettingsSections.listAssistant,
          tr('Assistant IA'),
          tr('Activer l’assistant de liste'),
          'ia ai assistant liste groq gemini openrouter pollinations cle api '
          'key quota limite classement relais'),
    ],
    if (p.manageLibrary) ...[
      _s(SettingsSections.library, tr('Analyse'),
          tr('Synchroniser la bibliothèque'), 'scan indexer refresh'),
      _s(SettingsSections.library, tr('Analyse'), tr('Médias à vérifier'),
          'review identification erreurs'),
      _s(SettingsSections.library, tr('Maintenance'),
          tr('Compléter les affiches et résumés'), 'posters metadata images'),
      _s(SettingsSections.library, tr('Maintenance'),
          tr('Réidentifier tout le catalogue'), 'identify match tmdb'),
      _s(SettingsSections.library, tr('Maintenance'),
          tr('Extraire les sous-titres'), 'subtitles srt ass'),
    ],
    if (p.deleteMedia)
      _s(SettingsSections.storage, tr('Stockage'), tr('Supprimer des médias'),
          'storage disk space delete free sorraa radarr sonarr'),
    if (p.manageUsers) ...[
      _s(SettingsSections.users, tr('Droits'), tr('Profil par défaut'),
          'default profile permissions inscription utilisateurs'),
      _s(SettingsSections.users, tr('Droits'), tr('Modifier plusieurs comptes'),
          'bulk multiple selection permissions utilisateurs'),
    ],
    _s(SettingsSections.access, tr('Demandes d’accès'), tr('Demandes d’accès'),
        'access requests inscription'),
    _s(SettingsSections.access, tr('Invitations'), tr('Invitations'),
        'invite code lien compte'),
  ];
}
