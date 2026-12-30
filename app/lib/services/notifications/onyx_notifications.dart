import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:onyx_push/onyx_push.dart';

import '../../l10n/tr.dart';
import '../../utils/app_platform.dart';
import '../new_episodes/new_episode_watch.dart';
import '../request_alerts/request_alert_watch.dart';
import 'notification_poster.dart';

/// Les notifications système de l'app : les afficher, et savoir laquelle on
/// vient de toucher (ADR-0059, ADR-0077).
///
/// Le seul fichier qui connaît `flutter_local_notifications` : le plugin ne
/// s'initialise qu'une fois par isolat, avec un seul rappel pour toutes les
/// notifications. Rien ici ne décide quoi annoncer : c'est [NewEpisodeWatch]
/// et [RequestAlertWatch].
abstract final class OnyxNotifications {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  /// Les canaux Android. Leurs identifiants sont définitifs : Android y
  /// attache les réglages que l'utilisateur a faits (son, silence), et en
  /// changer les remettrait à zéro.
  static const String _episodesChannelId = 'new_episodes';
  static const String requestsChannelId = 'new_requests';

  /// Le sort des demandes du compte. Seul le module natif des notifications
  /// instantanées y affiche (PushNotifier.kt).
  static const String myRequestsChannelId = 'my_requests';

  /// L'idée du soir, affichée elle aussi par le seul module natif.
  static const String tonightChannelId = 'tonight_idea';

  /// Les familles arrivées avec les réglages du compte. PushNotifier.kt choisit
  /// le canal d'après la famille du message.
  static const String togetherChannelId = 'together';
  static const String accountChannelId = 'account';
  static const String familyChannelId = 'family';

  /// Un pourcentage de plus : la notification change sans sonner.
  static const String progressChannelId = 'request_progress';

  /// Les canaux que seul le module natif remplit, nommés dans la langue de
  /// l'app : identifiant, nom, description.
  static List<(String, String, String)> pushChannels() => [
        (
          requestsChannelId,
          tr('Administration'),
          tr('Les demandes à traiter et la santé de votre serveur.'),
        ),
        (
          myRequestsChannelId,
          tr('Mes demandes'),
          tr('Votre demande est acceptée, refusée ou disponible.'),
        ),
        (
          _episodesChannelId,
          tr('Nouveaux épisodes'),
          tr('Un épisode vient de sortir pour une série que vous suivez.'),
        ),
        (
          tonightChannelId,
          tr('Films et listes'),
          tr('Vos listes, les nouveautés et l’idée du soir.'),
        ),
        (
          togetherChannelId,
          tr('À plusieurs'),
          tr('Les séances, les liens partagés et le Rétro.'),
        ),
        (
          accountChannelId,
          tr('Compte et sécurité'),
          tr('Les connexions à votre compte et les messages du serveur.'),
        ),
        (
          familyChannelId,
          tr('Famille'),
          tr('Le temps d’écran des enfants.'),
        ),
      ];

  /// L'icône de la barre d'état, `res/drawable/ic_stat_onyx.xml`. Android n'en
  /// garde que la silhouette : l'icône de l'app y deviendrait un carré blanc.
  static const String _androidIcon = 'ic_stat_onyx';

  static Future<void>? _initializing;

  /// Appelé quand une notification d'épisode est touchée pendant que l'app
  /// tourne. Posé à part de l'initialisation : la tâche de fond initialise
  /// aussi le plugin, parfois dans le même isolat, et ne doit pas effacer ce
  /// rappel. Une notification de demande n'a pas de charge : la toucher ouvre
  /// l'app, sans plus.
  static void Function(NewEpisodeAlert alert)? onOpen;

  static Future<void> initialize() => _initializing ??= _initialize();

  static Future<void> _initialize() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_androidIcon),
        // La permission se demande à son heure ([requestPermission]), pas à
        // l'initialisation : la tâche de fond n'a pas d'écran où la poser.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final alert = NewEpisodeAlert.fromPayload(response.payload);
        if (alert != null) onOpen?.call(alert);
      },
    );
  }

  /// La notification d'épisode qui a lancé l'app, si elle était fermée. Le
  /// rappel [onOpen] ne voit pas celle-là : il n'existait pas encore.
  static Future<NewEpisodeAlert?> launchAlert() async {
    await initialize();
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return NewEpisodeAlert.fromPayload(details.notificationResponse?.payload);
  }

  /// Pose la question du système. Rend faux quand elle est refusée — ou
  /// qu'Android ne la pose plus, après deux refus.
  static Future<bool> requestPermission() async {
    await initialize();
    if (AppPlatform.isAndroid) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.requestNotificationsPermission() ??
          false;
    }
    if (AppPlatform.isIOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, sound: true) ??
          false;
    }
    return false;
  }

  /// Affiche [alert]. Sans la permission, le système l'écarte en silence.
  static Future<void> showEpisode(NewEpisodeAlert alert) {
    return _show(
      id: alert.notificationId,
      title: alert.showTitle,
      body: alert.body,
      payload: alert.toPayload(),
      android: AndroidNotificationDetails(
        _episodesChannelId,
        tr('Nouveaux épisodes'),
        channelDescription:
            tr('Un épisode vient de sortir pour une série que vous suivez.'),
        // Dans le volet, avec son son, sans bandeau par-dessus l'écran : un
        // épisode n'a rien d'urgent.
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
    );
  }

  /// Affiche [alert], une demande faite par un autre compte, avec l'affiche
  /// du média quand elle arrive à temps.
  static Future<void> showRequest(NewRequestAlert alert) async {
    final title = alert.title;
    final body = alert.body;
    final poster = await NotificationPoster.load(alert.entry.posterUrl);
    final framed = poster == null ? null : await _framed(poster);
    final posterFile = poster?.filePath;
    return _show(
      id: alert.notificationId,
      title: title,
      body: body,
      iOS: DarwinNotificationDetails(
        attachments: [
          if (posterFile != null) DarwinNotificationAttachment(posterFile),
        ],
      ),
      android: AndroidNotificationDetails(
        // Repliée, l'affiche en vignette ; dépliée, en grand. La vignette se
        // cache alors pour ne pas montrer deux fois la même image.
        largeIcon:
            framed == null ? null : ByteArrayAndroidBitmap(framed.icon),
        styleInformation: framed == null
            ? null
            : BigPictureStyleInformation(
                ByteArrayAndroidBitmap(framed.picture),
                contentTitle: title,
                summaryText: body,
                hideExpandedLargeIcon: true,
              ),
        requestsChannelId,
        tr('Nouvelles demandes'),
        channelDescription:
            tr('Un compte de votre serveur vient de demander un film ou une '
                'série.'),
        // Même registre que les épisodes : l'administrateur la lira à son
        // heure, rien ne presse au point de couvrir l'écran.
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
    );
  }

  /// Null hors d'Android, ou quand l'affiche ne se met pas en forme : la
  /// notification part alors sans elle.
  static Future<({Uint8List icon, Uint8List picture})?> _framed(
      NotificationPoster poster) async {
    if (!AppPlatform.isAndroid) return null;
    try {
      return await const OnyxPush().framePoster(poster.bytes);
    } on Object catch (error) {
      debugPrint('OnyxNotifications: affiche non mise en forme ($error)');
      return null;
    }
  }

  static Future<void> _show({
    required int id,
    required String title,
    required String body,
    required AndroidNotificationDetails android,
    DarwinNotificationDetails iOS = const DarwinNotificationDetails(),
    String? payload,
  }) async {
    await initialize();
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(android: android, iOS: iOS),
      );
    } on Object catch (error) {
      debugPrint('OnyxNotifications: affichage refusé ($error)');
    }
  }
}
