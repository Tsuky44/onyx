import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// Ce qu'on voit en appuyant longtemps sur une notification : la grande
/// affiche, le parcours de la demande avec ses heures, les informations, et les
/// boutons d'iOS dessous.
///
/// Tout vient de la notification, que `NotificationService` a ouverte et
/// complétée. Seule l'affiche se demande au réseau, quand elle n'a pas eu le
/// temps d'arriver avec le message.
///
/// Le projet lie `UserNotificationsUI` à la main (`OTHER_LDFLAGS`). Ce fichier
/// n'en appelle aucun symbole, l'éditeur de liens retire donc le lien que pose
/// `import`, et iOS arrête l'extension avant sa première ligne : la carte reste
/// noire (vu le 2026-12-26).
final class NoticeContentController: UIViewController, UNNotificationContentExtension {
  private var host: UIHostingController<NoticeCard>?
  private var hostHeight: NSLayoutConstraint?
  private var loading: Task<Void, Never>?

  /// iOS la rappelle carte ouverte, quand l'étape suivante arrive.
  func didReceive(_ notification: UNNotification) {
    loading?.cancel()
    let content = notification.request.content
    let opened = OpenedNotice.read(content.userInfo)
    func card(poster: UIImage?, isComing: Bool = false) -> NoticeCard {
      NoticeCard(
        title: content.title,
        message: content.body,
        age: Self.age(of: notification.date),
        poster: poster,
        posterIsComing: isComing,
        steps: opened?.notice.steps ?? [],
        facts: opened?.notice.facts ?? [],
        progress: opened?.notice.progress)
    }
    if let poster = Self.poster(of: content) {
      show(card(poster: poster))
    } else if let url = opened?.notice.posterURL {
      show(card(poster: nil, isComing: true))
      loading = Task { @MainActor [weak self] in
        let poster = await PushPoster.load(url).flatMap(UIImage.init(data:))
        if !Task.isCancelled { self?.show(card(poster: poster)) }
      }
    } else {
      show(card(poster: nil))
    }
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
    host.view.backgroundColor = .clear
    addChild(host)
    host.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(host.view)
    // Accrochée en haut, à sa propre hauteur : si iOS donne moins de place
    // qu'il n'en faut, c'est le bas qui est coupé, jamais le titre.
    view.clipsToBounds = true
    let height = host.view.heightAnchor.constraint(equalToConstant: 0)
    NSLayoutConstraint.activate([
      host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      host.view.topAnchor.constraint(equalTo: view.topAnchor),
      height,
    ])
    host.didMove(toParent: self)
    self.host = host
    hostHeight = height
    fit()
  }

  /// iOS ne donne la vraie largeur qu'à la mise en page.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    fit()
  }

  /// Demande la hauteur que prend la carte à la largeur du moment.
  private func fit() {
    guard let host, let hostHeight, view.bounds.width > 0 else { return }
    let width = view.bounds.width
    let height = host.sizeThatFits(
      in: CGSize(width: width, height: .greatestFiniteMagnitude)
    ).height.rounded(.up)
    if hostHeight.constant != height { hostHeight.constant = height }
    let size = CGSize(width: width, height: height)
    if preferredContentSize != size { preferredContentSize = size }
  }

  /// « maintenant », « il y a 5 minutes », dans la langue du téléphone :
  /// l'extension n'a pas de textes traduits, et sa langue serait l'anglais.
  private static func age(of date: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.dateTimeStyle = .named
    formatter.locale = Locale(identifier: Locale.preferredLanguages.first ?? "fr")
    // Une horloge en avance ferait dire « dans 2 secondes ».
    let seconds = min(0, date.timeIntervalSinceNow)
    return formatter.localizedString(fromTimeInterval: seconds > -60 ? 0 : seconds)
  }

  /// La pièce jointe appartient à iOS : elle ne se lit qu'entre ces deux appels.
  /// La première est l'image du parcours, que la carte dessine elle-même.
  private static func poster(of content: UNNotificationContent) -> UIImage? {
    guard let url = content.attachments.first(where: { $0.identifier == "poster" })?.url, url.startAccessingSecurityScopedResource()
    else { return nil }
    defer { url.stopAccessingSecurityScopedResource() }
    return (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
  }
}
