/// Les adresses des pages des paramètres, pour les ouvrir d'ailleurs : une
/// entrée du menu du compte, l'accueil vide vers la bibliothèque, le tableau de
/// bord vers l'historique.
///
/// Une adresse désigne une page, pas une entrée de la navigation : plusieurs
/// pages partagent une catégorie (voir `settings_categories.dart`), et ouvrir
/// l'une ouvre sa catégorie à cet endroit.
abstract final class SettingsSections {
  static const account = 'account';

  /// Les groupes de l'administration. Ce qu'un compte règle pour lui s'ouvre
  /// depuis « Mon compte » (`openMyNotifications`).
  static const notifications = 'notifications';

  /// L'ancienne adresse des groupes, quand ils étaient un onglet
  /// d'« Utilisateurs ».
  static const notificationGroups = 'notification-groups';
  static const playback = 'playback';
  static const downloads = 'downloads';
  static const servers = 'servers';
  static const device = 'device';
  static const dashboard = 'dashboard';
  static const activity = 'activity';
  static const stats = 'stats';

  /// « Mes stats », celles du compte ; [stats] est celle du serveur.
  static const myStats = 'my-stats';

  /// « Mes enfants » ; [child] ouvre la page de l'un d'eux.
  static const children = 'children';
  static String child(int id) => 'child-$id';
  static const users = 'users';

  /// Les demandes d'accès et les invitations : un onglet sur un téléphone, une
  /// partie de [users] ailleurs.
  static const access = 'access';
  static const devices = 'devices';
  static const library = 'library';
  static const storage = 'storage';
  static const integrations = 'integrations';
  static const linkedServers = 'linked-servers';
  static const announcement = 'announcement';
  static const listAssistant = 'list-assistant';
  static const server = 'server';
  static const security = 'security';
  static const serverLogs = 'server-logs';
}
