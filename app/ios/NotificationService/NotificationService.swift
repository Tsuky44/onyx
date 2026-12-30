import UserNotifications

/// Ouvre les messages de l'app avant qu'iOS les affiche.
///
/// iOS la lance dans son propre processus, app fermée ou non, et lui laisse
/// environ trente secondes. Ni Apple ni le relais n'ont lu le texte : les clés
/// sont sur l'appareil (ADR 2026-12-24).
final class NotificationService: UNNotificationServiceExtension {
  private var deliver: ((UNNotificationContent) -> Void)?
  private var content: UNMutableNotificationContent?
  private var download: Task<Void, Never>?
  private let lock = NSLock()

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
      contentHandler(request.content)
      return
    }
    deliver = contentHandler
    self.content = content

    guard let announcement = announcement(in: content) else {
      // Rien à montrer que le texte neutre du relais : sans déranger.
      hush(content)
      finish()
      return
    }
    content.title = announcement.title
    content.body = announcement.body
    if announcement.quiet { hush(content) }
    let opened = announcement.opened
    content.threadIdentifier = opened.notice.thread
    content.categoryIdentifier = OpenedNotice.category
    do {
      try opened.attach(to: &content.userInfo)
    } catch {
      // La notification s'affiche ; l'appui long n'aura que le texte.
      NSLog("OnyxPush: détail non joint")
    }
    download = Task { @MainActor in
      if let url = announcement.posterURL, let poster = await PushPoster.load(url) {
        content.attachments = Self.attachments(poster, from: url, steps: opened.notice.steps)
      }
      // L'activité en direct n'a pas le réseau : ses images l'attendent.
      if let id = announcement.liveID, let shelf = LiveShelf() {
        await LivePictures.fetch(
          poster: announcement.posterURL, backdrop: opened.notice.backdropURL, id: id, on: shelf)
      }
      await PushCategory.register()
      await Self.retire(replacedBy: opened, keeping: request.identifier)
      finish()
    }
  }

  /// iOS s'impatiente : le texte part sans l'affiche.
  override func serviceExtensionTimeWillExpire() {
    download?.cancel()
    finish()
  }

  /// L'affiche et l'impatience d'iOS peuvent arriver ensemble, de deux fils :
  /// une seule rend la notification.
  private func finish() {
    let pending = lock.withLock {
      defer { deliver = nil }
      return deliver
    }
    if let pending, let content { pending(content) }
  }

  private func announcement(in content: UNNotificationContent) -> PushAnnouncement? {
    guard let vault = PushKeychain() else { return nil }
    do {
      return try PushAnnouncement.read(content.userInfo, store: PushStore(vault: vault))
    } catch {
      // Le texte neutre s'affiche ; la raison ne sert qu'à qui branche Xcode.
      NSLog("OnyxPush: message illisible (%@)", String(describing: type(of: error)))
      return nil
    }
  }

  /// Une demande n'a qu'une notification : la nouvelle étape prend la place de
  /// la précédente au lieu de s'y ajouter.
  ///
  /// iOS met lui-même à jour celle qui porte le même identifiant
  /// (`apns-collapse-id`, relay/src/apns.ts) : la retirer la ferait disparaître
  /// puis revenir. Restent celles d'un serveur ou d'un relais d'avant, sans nom.
  private static func retire(replacedBy opened: OpenedNotice, keeping current: String) async {
    let center = UNUserNotificationCenter.current()
    let old = await center.deliveredNotifications().filter {
      $0.request.identifier != current
        && OpenedNotice.read($0.request.content.userInfo).map(opened.replaces) ?? false
    }
    center.removeDeliveredNotifications(withIdentifiers: old.map(\.request.identifier))
  }

  private func hush(_ content: UNMutableNotificationContent) {
    content.sound = nil
    content.interruptionLevel = .passive
  }

  /// L'image du parcours d'abord : c'est la première qu'iOS montre quand il se
  /// passe de notre carte. Celle-ci prend l'affiche, `poster`.
  private static func attachments(_ poster: Data, from url: URL, steps: [PushNotice.Step])
    -> [UNNotificationAttachment]
  {
    let type = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
    let clip = NoticePicture.thumbnail.dictionaryRepresentation
    return [
      NoticePicture.draw(poster: poster, steps: steps).flatMap {
        attachment(
          "steps", $0, type: "jpg",
          options: [UNNotificationAttachmentOptionsThumbnailClippingRectKey: clip])
      },
      attachment("poster", poster, type: type),
    ].compactMap { $0 }
  }

  private static func attachment(
    _ name: String, _ data: Data, type: String, options: [AnyHashable: Any]? = nil
  ) -> UNNotificationAttachment? {
    do {
      // iOS déplace le fichier chez lui, et reconnaît l'image à son extension :
      // une copie à part, à chaque message.
      let file = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension(type)
      try data.write(to: file)
      return try UNNotificationAttachment(identifier: name, url: file, options: options)
    } catch {
      // L'annonce part sans affiche ; la carte ira la chercher.
      return nil
    }
  }
}
