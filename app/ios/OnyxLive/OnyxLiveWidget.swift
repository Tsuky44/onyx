import ActivityKit
import SwiftUI
import WidgetKit

@main
struct OnyxLiveBundle: WidgetBundle {
  var body: some Widget { OnyxLiveWidget() }
}

/// Les demandes en route sur l'écran verrouillé et dans la Dynamic Island. Le
/// serveur les fait avancer par le relais ; rien ici ne va sur le réseau.
struct OnyxLiveWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: OnyxLiveActivity.self) { context in
      LiveCardView(board: LiveBoard(context), place: .lockScreen)
        .activityBackgroundTint(LiveStyle.background)
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      // Déchiffré une fois pour tout l'îlot.
      let board = LiveBoard(context)
      return DynamicIsland {
        // Rien à côté de la caméra : l'image y monte.
        DynamicIslandExpandedRegion(.bottom) {
          LiveCardView(board: board, place: .island)
        }
      } compactLeading: {
        Thumbs(rows: board.rows, height: 24)
      } compactTrailing: {
        Trailing(state: board.state)
      } minimal: {
        Ring(step: board.state.step, percent: board.state.progress)
      }
      // L'image va jusqu'au bord, où elle se fond dans le noir qu'impose iOS.
      .contentMargins(.all, 0, for: .expanded)
      .keylineTint(LiveStyle.color(of: board.state.step))
    }
  }
}

/// Ce que montre la carte : l'état reçu du serveur, et ce que l'app a rangé sur
/// le téléphone.
struct LiveBoard {
  struct Row: Identifiable {
    let id: Int
    let item: OnyxLiveActivity.Item
    /// Nil quand rien n'ouvre son titre.
    let card: LiveCard?
    let thumb: Data?
  }

  let state: OnyxLiveActivity.ContentState
  let rows: [Row]
  /// L'image paysage de la demande, quand il n'y en a qu'une.
  let backdrop: Data?
  let words: LiveWords
  let isStale: Bool

  init(_ context: ActivityViewContext<OnyxLiveActivity>) {
    let shelf = LiveShelf()
    state = context.state
    isStale = context.isStale
    words = LiveWords(shelf?.words() ?? [:])
    rows = context.state.shown.enumerated().map { index, item in
      Row(
        id: index, item: item,
        // Un relais d'avant ne détaille pas : la demande porte alors le nom de
        // l'activité (`LiveActivities.dress`).
        card: item.card.flatMap { shelf?.open($0) }
          ?? shelf?.card(item.id.isEmpty ? context.activityID : item.id),
        thumb: shelf?.picture(.thumb, item.id))
    }
    backdrop =
      context.state.count == 1 ? shelf?.picture(.wide, context.state.shown[0].id) : nil
  }

  /// Les demandes qui n'ont pas leur ligne.
  func hidden(in place: LiveCardView.Place) -> Int {
    max(0, state.count - min(rows.count, place.lines))
  }

  func title(of row: Row) -> String { row.card?.title ?? words[row.item.step] }

  /// « Rangement · 52 % » : l'icône a pris la place du pourcentage.
  func label(of item: OnyxLiveActivity.Item) -> String {
    let word = words[item.step]
    return item.step == "import" && item.hasPercent ? "\(word) · \(item.progress) %" : word
  }

  func isWaiting(_ item: OnyxLiveActivity.Item) -> Bool { isStale && !item.isOver }
}

/// Les mots de l'app, dans sa langue. Ceux d'ici servent tant qu'elle n'a pas
/// rangé les siens.
struct LiveWords {
  private let words: [String: String]

  init(_ saved: [String: String]) {
    let french = Locale.preferredLanguages.first?.hasPrefix("fr") ?? true
    words = (french ? Self.french : Self.english).merging(saved) { $1 }
  }

  subscript(key: String) -> String { words[key] ?? "" }

  func more(_ count: Int) -> String {
    self["more"].replacingOccurrences(of: "{0}", with: "\(count)")
  }

  private static let french = [
    "download": "Téléchargement", "stalled": "Téléchargement", "import": "Rangement",
    "ready": "Disponible", "failed": "Échec", "arrival": "Prêt vers",
    "estimate": "Calcul de l’heure de fin", "blocked": "Bloqué pour l’instant",
    "almost": "Presque prêt", "watch": "Prêt à regarder", "error": "Le téléchargement a échoué",
    "stale": "En attente de nouvelles du serveur", "more": "et {0} de plus",
  ]
  private static let english = [
    "download": "Download", "stalled": "Download", "import": "Adding to library",
    "ready": "Available", "failed": "Failed", "arrival": "Ready around",
    "estimate": "Working out the end time", "blocked": "Stuck for now",
    "almost": "Almost ready", "watch": "Ready to watch", "error": "The download failed",
    "stale": "Waiting for news from the server", "more": "and {0} more",
  ]
}
