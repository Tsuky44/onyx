import SwiftUI
import UIKit

enum LiveStyle {
  static let background = Color(red: 0.059, green: 0.067, blue: 0.078)
  static let blue = Color(red: 0.302, green: 0.639, blue: 1)

  static func color(of step: String) -> Color {
    switch step {
    case "ready": .green
    case "failed": .red
    case "stalled": .orange
    default: blue
    }
  }
}

/// La carte : l'image du film fondue dans le noir, son titre, où en est la
/// demande et quand elle sera prête, puis une barre par étape. À plusieurs
/// demandes, une ligne chacune.
///
/// iOS coupe ce qui dépasse 160 points de haut, sans prévenir, et la Dynamic
/// Island en garde déjà [camera] à hauteur de la caméra. D'où des hauteurs
/// fixes, et des textes qui ne grandissent pas avec le réglage du téléphone.
struct LiveCardView: View {
  enum Place {
    case lockScreen, island

    /// Une de plus déborderait.
    var lines: Int { self == .lockScreen ? 3 : 2 }

    /// Dans la Dynamic Island, iOS masque 13 points tout autour, coins très ronds
    /// compris : le texte s'en écarte.
    var margin: CGFloat { self == .lockScreen ? 18 : 26 }
  }

  /// La hauteur de la caméra, au-dessus de la carte : l'image la dépasse.
  private static let camera: CGFloat = 36.5

  let board: LiveBoard
  let place: Place

  var body: some View {
    Group {
      if board.state.count == 1, let row = board.rows.first {
        single(row)
      } else {
        several
      }
    }
    .foregroundStyle(.white)
    .padding(.horizontal, place.margin)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .background(alignment: .topTrailing) { backdrop }
    .dynamicTypeSize(.large)
    .environment(\.colorScheme, .dark)
  }

  private func single(_ row: LiveBoard.Row) -> some View {
    let large = place == .lockScreen
    return VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: board.title(of: row))
        .font(.system(size: large ? 17 : 15, weight: .semibold))
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: large ? 230 : 212, alignment: .leading)
        .shadow(color: .black.opacity(0.6), radius: 3)
      Spacer(minLength: 4)
      Headline(board: board, row: row, size: large ? 28 : 24)
      Segments(board: board, row: row, height: large ? 5.5 : 5, gap: 4)
        .padding(.top, large ? 9 : 11)
    }
    .padding(.top, large ? 16 : 3.5)
    .padding(.bottom, large ? 14.5 : 26)
    .frame(height: large ? 136 : 160 - Self.camera)
  }

  private var several: some View {
    let rows = Array(board.rows.prefix(place.lines))
    let dense = rows.count > 2
    let hidden = board.hidden(in: place)
    return VStack(alignment: .leading, spacing: dense ? 8 : (place == .lockScreen ? 12 : 11)) {
      ForEach(rows) { row in
        Line(
          board: board, row: row, height: dense ? 36 : (place == .lockScreen ? 46 : 42),
          dense: dense,
          more: hidden > 0 && row.id == rows.last?.id ? board.words.more(hidden) : nil)
      }
    }
    .padding(.top, place == .lockScreen ? (dense ? 14 : 16) : 4.5)
    .padding(.bottom, place == .lockScreen ? (dense ? 14 : 16) : 22)
  }

  /// L'image se fond à gauche, sous le titre, et en bas, sous la barre. Dans la
  /// Dynamic Island elle se fond aussi avant les bords, qu'iOS arrondit.
  @ViewBuilder private var backdrop: some View {
    if let image = board.backdrop.flatMap(UIImage.init(data:)) {
      let island = place == .island
      Image(uiImage: image).resizable().scaledToFill()
        .frame(width: island ? 223 : 235, height: island ? 125 : 132)
        .clipped()
        .mask {
          fade(
            island ? [(0, 0), (1, 0.42), (1, 0.72), (0, 0.95)] : [(0, 0), (1, 0.55), (1, 1)],
            from: .leading, to: .trailing)
        }
        .mask {
          fade(
            island ? [(0, 0), (1, 0.11), (1, 0.48), (0, 0.88)] : [(1, 0), (1, 0.45), (0, 1)],
            from: .top, to: .bottom)
        }
        .offset(y: island ? 17 - Self.camera : 0)
        .accessibilityHidden(true)
    }
  }

  /// [stops] : l'opacité, et où.
  private func fade(_ stops: [(Double, CGFloat)], from start: UnitPoint, to end: UnitPoint)
    -> LinearGradient
  {
    LinearGradient(
      stops: stops.map { Gradient.Stop(color: .black.opacity($0.0), location: $0.1) },
      startPoint: start, endPoint: end)
  }
}

/// « 15 % », et à côté « Téléchargement » sur « Prêt vers 20:26 ».
private struct Headline: View {
  let board: LiveBoard
  let row: LiveBoard.Row
  let size: CGFloat

  var body: some View {
    HStack(spacing: 10) {
      if OnyxLiveActivity.Item.isDownload(row.item.step) {
        Percent(step: row.item.step, percent: row.item.progress)
          .font(.system(size: size, weight: .bold).monospacedDigit())
      } else {
        StepIcon(step: row.item.step).font(.system(size: size * 0.92, weight: .semibold))
      }
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: board.label(of: row.item)).font(.system(size: 13, weight: .semibold))
        Status(board: board, item: row.item).font(.system(size: 12))
      }
      .lineLimit(1)
      Spacer(minLength: 0)
    }
    .frame(height: size + 6)
    .accessibilityElement(children: .combine)
  }
}

/// Une demande parmi d'autres.
private struct Line: View {
  let board: LiveBoard
  let row: LiveBoard.Row
  let height: CGFloat
  /// À trois, l'heure passe à droite du titre.
  let dense: Bool
  let more: String?

  var body: some View {
    HStack(spacing: 11) {
      Poster(data: row.thumb, step: row.item.step, height: height)
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 8) {
          Text(verbatim: board.title(of: row)).font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
          Spacer(minLength: 0)
          if dense { status }
          trailing
        }
        if !dense {
          HStack(spacing: 8) {
            status
            Spacer(minLength: 0)
            rest
          }
        } else if more != nil {
          rest
        }
        Spacer(minLength: 3)
        Segments(board: board, row: row, height: 4.4, gap: 3)
      }
    }
    .frame(height: height)
    .accessibilityElement(children: .combine)
  }

  private var status: some View {
    Status(board: board, item: row.item, short: dense).font(.system(size: 12)).lineLimit(1)
  }

  @ViewBuilder private var rest: some View {
    if let more {
      Text(verbatim: more).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
        .lineLimit(1)
    }
  }

  private var trailing: some View {
    HStack(spacing: 5) {
      if !OnyxLiveActivity.Item.isDownload(row.item.step) {
        StepIcon(step: row.item.step)
      }
      if row.item.hasPercent { Percent(step: row.item.step, percent: row.item.progress) }
    }
    .font(.system(size: 14, weight: .semibold).monospacedDigit())
  }
}

/// « Prêt vers 21:17 », ou ce qui se passe quand l'heure ne se devine pas.
private struct Status: View {
  let board: LiveBoard
  let item: OnyxLiveActivity.Item
  /// L'heure seule.
  var short = false

  var body: some View { text.foregroundStyle(.white.opacity(0.72)) }

  private var text: Text {
    if board.isWaiting(item) { return Text(verbatim: board.words["stale"]) }
    if item.isMoving, let arrival = item.arrival {
      let time = Text(arrival, style: .time)
      return short ? time : Text(verbatim: board.words["arrival"] + " ") + time
    }
    let key =
      switch item.step {
      case "ready": "watch"
      case "failed": "error"
      case "stalled": "blocked"
      default: item.progress < 100 ? "estimate" : "almost"
      }
    return Text(verbatim: board.words[key])
  }
}

/// Le parcours : demandée, acceptée, trouvée, téléchargée, prête. L'étape en
/// cours se remplit.
private struct Segments: View {
  private static let count = 5

  let board: LiveBoard
  let row: LiveBoard.Row
  let height: CGFloat
  let gap: CGFloat

  private var item: OnyxLiveActivity.Item { row.item }

  private var current: Int {
    switch item.step {
    case "ready": Self.count
    case "import": Self.count - 1
    default: Self.count - 2
    }
  }

  var body: some View {
    HStack(spacing: gap) {
      ForEach(0..<Self.count, id: \.self) { index in
        if index == current {
          Bar(board: board, row: row, height: height)
        } else {
          Capsule().fill(index < current ? Color.green : Color.white.opacity(0.2))
        }
      }
    }
    .frame(height: height)
    .accessibilityHidden(true)
  }
}

/// La barre de l'étape, que le téléphone fait glisser seul jusqu'à l'heure prévue :
/// chaque nouvelle du serveur la recale. Sans heure, ou sans nouvelle depuis
/// longtemps, elle s'arrête au dernier pourcentage connu.
private struct Bar: View {
  let board: LiveBoard
  let row: LiveBoard.Row
  let height: CGFloat

  private var color: Color { LiveStyle.color(of: row.item.step) }

  var body: some View {
    Capsule().fill(.white.opacity(0.2)).overlay {
      if row.item.step == "failed" {
        color
      } else {
        // Seul le style d'iOS avance de lui-même. Son épaisseur change d'une
        // version à l'autre : agrandi, puis coupé à la nôtre.
        progress
          .progressViewStyle(.linear)
          .tint(color)
          .scaleEffect(x: 1, y: 3)
      }
    }
    .frame(height: height)
    .clipShape(Capsule())
  }

  @ViewBuilder private var progress: some View {
    if !board.isStale,
      let journey = row.item.journey(from: board.state.at, to: row.card?.stageEnd),
      journey.upperBound > .now
    {
      ProgressView(timerInterval: journey, countsDown: false) {
        EmptyView()
      } currentValueLabel: {
        // iOS y écrirait un décompte, sous la barre.
        EmptyView()
      }
    } else {
      ProgressView(value: Double(min(max(row.item.progress, 0), 100)), total: 100)
    }
  }
}

/// Ce qui remplace le pourcentage du téléchargement une fois celui-ci passé.
struct StepIcon: View {
  let step: String

  private var name: String {
    switch step {
    case "ready": "checkmark.circle.fill"
    case "failed": "exclamationmark.triangle.fill"
    default: "folder.fill"
    }
  }

  var body: some View {
    Image(systemName: name).foregroundStyle(LiveStyle.color(of: step))
  }
}

/// « 42 % », de la couleur de l'étape quand ce n'est pas le téléchargement.
struct Percent: View {
  let step: String
  let percent: Int

  var body: some View {
    Text(verbatim: "\(percent) %")
      .foregroundStyle(step == "download" ? .white : LiveStyle.color(of: step))
      .lineLimit(1).fixedSize()
  }
}

/// À droite de la caméra, îlot replié. À côté de celui d'une autre app, il ne
/// reste que 28 points, et iOS coupe ce qui dépasse : un texte court, qui rétrécit
/// au besoin, et jamais l'icône en plus.
struct Trailing: View {
  let state: OnyxLiveActivity.ContentState

  var body: some View {
    Group {
      if OnyxLiveActivity.Item.hasPercent(state.step, state.progress) {
        // Une espace fine, insécable.
        Text(verbatim: "\(state.progress)\u{202F}%")
          .foregroundStyle(state.step == "download" ? .white : LiveStyle.color(of: state.step))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
      } else {
        StepIcon(step: state.step)
      }
    }
    .font(.system(size: 12, weight: .semibold).monospacedDigit())
  }
}

/// La Dynamic Island partagée avec une autre app : il n'y a la place que d'un
/// rond.
struct Ring: View {
  let step: String
  let percent: Int

  var body: some View {
    if !OnyxLiveActivity.Item.hasPercent(step, percent) {
      StepIcon(step: step)
    } else {
      ProgressView(value: Double(min(max(percent, 0), 100)), total: 100) {
        EmptyView()
      } currentValueLabel: {
        Text(verbatim: "\(percent)").font(.system(size: 9, weight: .bold))
      }
      .progressViewStyle(.circular)
      .tint(LiveStyle.color(of: step))
    }
  }
}

/// Une affiche, deux quand il y a plusieurs demandes.
struct Thumbs: View {
  let rows: [LiveBoard.Row]
  let height: CGFloat

  var body: some View {
    HStack(spacing: -height * 0.3) {
      ForEach(rows.prefix(2)) { row in
        Poster(data: row.thumb, step: row.item.step, height: height)
          .zIndex(Double(-row.id))
      }
    }
  }
}

private struct Poster: View {
  let data: Data?
  let step: String
  let height: CGFloat

  private var size: CGSize { CGSize(width: height * 2 / 3, height: height) }

  /// Réduite à sa place : iOS refuse une activité dont les images sont trop
  /// grandes pour elle.
  private var image: UIImage? {
    data.flatMap(UIImage.init(data:))?
      .preparingThumbnail(of: CGSize(width: size.width * 3, height: size.height * 3))
  }

  var body: some View {
    Group {
      if let image {
        Image(uiImage: image).resizable().scaledToFill()
      } else {
        LiveStyle.color(of: step).opacity(0.35)
          .overlay { Image(systemName: "film").font(.system(size: height * 0.38)) }
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(RoundedRectangle(cornerRadius: height * 0.14, style: .continuous))
    .accessibilityHidden(true)
  }
}
