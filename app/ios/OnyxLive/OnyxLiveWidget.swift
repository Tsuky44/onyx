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
        DynamicIslandExpandedRegion(.leading) {
          Group {
            // Les lignes prennent toute la place dessous : ce qui n'y tient pas
            // se dit ici.
            if board.hidden(in: .island) > 0 {
              Text(verbatim: board.words.more(board.hidden(in: .island))).font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
            } else {
              AppName()
            }
          }
          .padding(.leading, 6)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Percent(step: board.state.step, percent: board.state.progress)
            .font(.headline.monospacedDigit()).padding(.trailing, 6)
        }
        DynamicIslandExpandedRegion(.bottom) {
          LiveCardView(board: board, place: .island)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
      } compactLeading: {
        Thumbs(rows: board.rows, height: 24)
      } compactTrailing: {
        Percent(step: board.state.step, percent: board.state.progress)
          .font(.subheadline.monospacedDigit())
      } minimal: {
        Ring(step: board.state.step, percent: board.state.progress)
      }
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
  let banner: Data?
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
    banner = context.state.shown.lazy.compactMap { shelf?.picture(.banner, $0.id) }.first
  }

  /// Les demandes qui n'ont pas leur ligne.
  func hidden(in place: LiveCardView.Place) -> Int {
    max(0, state.count - min(rows.count, place.lines))
  }

  func title(of row: Row) -> String { row.card?.title ?? words[row.item.step] }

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
    "download": "Téléchargement en cours", "stalled": "Téléchargement bloqué",
    "import": "Rangement dans la bibliothèque", "ready": "Disponible",
    "failed": "Le téléchargement a échoué", "arrival": "Prêt vers",
    "stale": "En attente de nouvelles du serveur", "more": "et {0} de plus",
  ]
  private static let english = [
    "download": "Downloading", "stalled": "Download stuck", "import": "Adding to the library",
    "ready": "Available", "failed": "The download failed", "arrival": "Ready around",
    "stale": "Waiting for news from the server", "more": "and {0} more",
  ]
}
