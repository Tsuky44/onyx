import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// Ce qu'on voit en appuyant longtemps sur une notification : la grande
/// affiche, le parcours de la demande avec ses heures, les informations, et les
/// boutons d'iOS dessous.
///
/// Tout vient de la notification, que `NotificationService` a ouverte et
/// complétée : rien n'est demandé au réseau.
final class NoticeContentController: UIViewController, UNNotificationContentExtension {
  func didReceive(_ notification: UNNotification) {
    let content = notification.request.content
    let opened = OpenedNotice.read(content.userInfo)
    show(
      NoticeCard(
        title: content.title,
        message: content.body,
        poster: Self.poster(of: content),
        steps: opened?.notice.steps ?? [],
        facts: opened?.notice.facts ?? [],
        progress: opened?.notice.progress))
    // Les boutons dépendent du message : iOS les accepte ici, alors qu'une
    // catégorie les fixerait pour toutes les notifications. Tous ouvrent l'app,
    // qui sait lire un film ou demander le motif d'un refus.
    extensionContext?.notificationActions = (opened?.notice.actions ?? []).map {
      UNNotificationAction(identifier: $0.id, title: $0.label, options: [.foreground])
    }
  }

  private func show(_ card: NoticeCard) {
    children.forEach {
      $0.willMove(toParent: nil)
      $0.view.removeFromSuperview()
      $0.removeFromParent()
    }
    let host = UIHostingController(rootView: card)
    host.sizingOptions = .preferredContentSize
    host.view.backgroundColor = .clear
    addChild(host)
    host.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(host.view)
    NSLayoutConstraint.activate([
      host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      host.view.topAnchor.constraint(equalTo: view.topAnchor),
      host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    host.didMove(toParent: self)
    let width = view.bounds.width > 0 ? view.bounds.width : 360
    preferredContentSize = host.sizeThatFits(
      in: CGSize(width: width, height: .greatestFiniteMagnitude))
  }

  /// La pièce jointe appartient à iOS : elle ne se lit qu'entre ces deux appels.
  private static func poster(of content: UNNotificationContent) -> UIImage? {
    guard let url = content.attachments.first?.url, url.startAccessingSecurityScopedResource()
    else { return nil }
    defer { url.stopAccessingSecurityScopedResource() }
    return (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
  }
}
