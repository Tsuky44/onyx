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
      if let poster = announcement.posterURL, let attachment = await Self.attachment(from: poster) {
        content.attachments = [attachment]
      }
      await Self.registerCategory()
      await Self.retire(replacedBy: opened)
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
  private static func retire(replacedBy opened: OpenedNotice) async {
    let center = UNUserNotificationCenter.current()
    let old = await center.deliveredNotifications().filter {
      OpenedNotice.read($0.request.content.userInfo).map(opened.replaces) ?? false
    }
    center.removeDeliveredNotifications(withIdentifiers: old.map(\.request.identifier))
  }

  /// iOS ne montre la carte de l'appui long que pour une catégorie déclarée.
  /// `flutter_local_notifications` pose les siennes au lancement de l'app, et
  /// effacerait la nôtre si l'app la déclarait avant lui.
  private static func registerCategory() async {
    let center = UNUserNotificationCenter.current()
    let known = await center.notificationCategories()
    guard !known.contains(where: { $0.identifier == OpenedNotice.category }) else { return }
    center.setNotificationCategories(
      known.union([
        UNNotificationCategory(
          identifier: OpenedNotice.category, actions: [], intentIdentifiers: [])
      ]))
  }

  private func hush(_ content: UNMutableNotificationContent) {
    content.sound = nil
    content.interruptionLevel = .passive
  }

  private static func attachment(from url: URL) async -> UNNotificationAttachment? {
    let configuration = URLSessionConfiguration.ephemeral
    // L'annonce attend l'affiche : passé ce délai, elle vaut mieux sans.
    configuration.timeoutIntervalForResource = 5
    do {
      let (file, response) = try await URLSession(configuration: configuration).download(from: url)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
      // iOS reconnaît l'image à son extension, que le téléchargement n'a pas.
      let named = file.deletingLastPathComponent()
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension(url.pathExtension.isEmpty ? "jpg" : url.pathExtension)
      try FileManager.default.moveItem(at: file, to: named)
      return try UNNotificationAttachment(identifier: "poster", url: named)
    } catch {
      // L'annonce part sans affiche.
      return nil
    }
  }
}
