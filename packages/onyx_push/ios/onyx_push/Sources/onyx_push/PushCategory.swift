import UserNotifications

/// La catégorie qui fait apparaître la carte de l'appui long
/// (`app/ios/NoticeContent`). Sans elle, iOS montre sa vue à lui : le texte et
/// l'affiche entière, sans parcours ni boutons.
enum PushCategory {
  /// La déclare et attend qu'iOS la connaisse.
  ///
  /// L'app le fait à son lancement. L'extension le refait avant de rendre un
  /// message, au cas où : la déclaration est asynchrone et ne dit pas quand elle
  /// est faite, et une notification rendue trop tôt gardait la vue d'iOS (vu le
  /// 2026-12-26, version 1.3.18).
  ///
  /// Toujours redite, même quand iOS dit la connaître : après une mise à jour de
  /// l'app, l'appui long montrait sa vue à lui (vu le 2026-12-30).
  static func register() async {
    let center = UNUserNotificationCenter.current()
    let known = await center.notificationCategories()
      .filter { $0.identifier != OpenedNotice.category }
    center.setNotificationCategories(
      known.union([
        UNNotificationCategory(
          identifier: OpenedNotice.category, actions: [], intentIdentifiers: [])
      ]))
    // Une seconde au plus : l'annonce vaut mieux sans sa carte qu'en retard.
    for _ in 0..<10 {
      if hasOurs(await center.notificationCategories()) { return }
      try? await Task.sleep(for: .milliseconds(100))
    }
  }

  private static func hasOurs(_ categories: Set<UNNotificationCategory>) -> Bool {
    categories.contains { $0.identifier == OpenedNotice.category }
  }
}
