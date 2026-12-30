import SwiftUI
import UIKit

/// Les couleurs de la carte de l'appui long (`NoticeContent/NoticeCard.swift`) :
/// une demande a la même allure partout.
enum LiveStyle {
  static let background = Color(red: 0.082, green: 0.09, blue: 0.098)

  static func color(of step: String) -> Color {
    switch step {
    case "ready": .green
    case "failed": .red
    case "stalled": .orange
    default: .blue
    }
  }
}

/// La carte : l'affiche en bannière, puis le titre, l'avancement et le parcours.
/// À plusieurs demandes, une ligne chacune.
///
/// iOS coupe ce qui dépasse 160 points de haut, sans prévenir, et la Dynamic
/// Island en garde déjà une quarantaine à hauteur de la caméra : elle montre donc
/// une ligne de moins, et les textes ne grandissent pas avec le réglage du
/// téléphone.
struct LiveCardView: View {
  enum Place {
    case lockScreen, island

    /// Une de plus déborderait.
    var lines: Int { self == .lockScreen ? 3 : 2 }

    var picture: LiveShelf.Picture { self == .lockScreen ? .banner : .island }
  }

  /// La hauteur de la caméra, au-dessus de la carte : l'affiche la dépasse, et iOS
  /// coupe le surplus à la forme de l'îlot.
  private static let camera: CGFloat = 44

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
    // Une affiche claire reste claire derrière le texte de l'îlot.
    .shadow(color: .black.opacity(place == .lockScreen ? 0 : 0.7), radius: 2)
    // Dans la Dynamic Island, le texte s'écarte des coins, très ronds.
    .padding(.horizontal, place == .lockScreen ? 16 : 24)
    .padding(.bottom, place == .lockScreen ? 12 : 14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background { banner.padding(.top, place == .lockScreen ? 0 : -Self.camera) }
    .dynamicTypeSize(.large)
    .environment(\.colorScheme, .dark)
  }

  private func single(_ row: LiveBoard.Row) -> some View {
    VStack(alignment: .leading, spacing: place == .lockScreen ? 9 : 6) {
      switch place {
      case .lockScreen:
        HStack(alignment: .center, spacing: 12) {
          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: board.title(of: row)).font(.headline).lineLimit(1)
            Status(board: board, row: row).font(.subheadline)
          }
          Spacer(minLength: 0)
          Percent(step: row.item.step, percent: row.item.progress)
            .font(.title2.monospacedDigit())
        }
        Bar(board: board, item: row.item)
      case .island:
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text(verbatim: board.title(of: row)).font(.headline).lineLimit(1)
          Spacer(minLength: 0)
          Status(board: board, row: row).font(.footnote).layoutPriority(1)
        }
        HStack(spacing: 10) {
          Bar(board: board, item: row.item)
          Percent(step: row.item.step, percent: row.item.progress)
            .font(.subheadline.monospacedDigit())
        }
      }
      if let steps = row.card?.steps, !steps.isEmpty { Steps(steps: steps, step: row.item.step) }
    }
    .padding(.top, place == .lockScreen ? 24 : 4)
  }

  private var several: some View {
    VStack(alignment: .leading, spacing: 7) {
      ForEach(board.rows.prefix(place.lines)) { Line(board: board, row: $0) }
      if board.hidden(in: place) > 0 {
        Text(verbatim: board.words.more(board.hidden(in: place))).font(.caption2)
          .foregroundStyle(.white.opacity(0.7))
      }
    }
    .padding(.top, place == .lockScreen ? 12 : 4)
  }

  private var banner: some View {
    LiveStyle.background
      .overlay(alignment: .top) {
        if let image = board.banners[place.picture].flatMap(UIImage.init(data:)) {
          Image(uiImage: image).resizable().scaledToFill()
        }
      }
      .clipped()
      .overlay {
        LinearGradient(
          stops: veil.map {
            Gradient.Stop(color: LiveStyle.background.opacity($0.0), location: $0.1)
          },
          startPoint: .top, endPoint: .bottom)
      }
      .accessibilityHidden(true)
  }

  /// Ce qui assombrit l'affiche sous le texte : opacité, hauteur. Plus léger dans
  /// la Dynamic Island, où elle remplace le fond noir d'iOS.
  private var veil: [(Double, CGFloat)] {
    if place == .island { return [(0, 0), (0.42, 0.3), (0.62, 0.6), (0.75, 1)] }
    // Claire là où est le titre d'une seule demande, sombre sous des lignes.
    let top = board.state.count == 1 ? 0.3 : 0.65
    return [(top, 0), (top + 0.2, 0.35), (0.94, 0.72), (1, 1)]
  }
}

/// Une demande parmi d'autres.
private struct Line: View {
  let board: LiveBoard
  let row: LiveBoard.Row

  var body: some View {
    HStack(spacing: 10) {
      Poster(data: row.thumb, step: row.item.step, height: 32)
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 8) {
          Text(verbatim: board.title(of: row)).font(.subheadline.weight(.semibold)).lineLimit(1)
          Spacer(minLength: 0)
          Percent(step: row.item.step, percent: row.item.progress)
            .font(.subheadline.monospacedDigit())
        }
        if row.item.step == "download", !board.isWaiting(row.item) {
          Bar(board: board, item: row.item)
        } else {
          Status(board: board, row: row).font(.caption2)
        }
      }
    }
    .accessibilityElement(children: .combine)
  }
}

/// « Prêt vers 21:17 », ou ce qui se passe quand l'heure ne se devine pas.
private struct Status: View {
  let board: LiveBoard
  let row: LiveBoard.Row

  var body: some View {
    text
      .foregroundStyle(row.item.isOver ? LiveStyle.color(of: row.item.step) : .white.opacity(0.8))
      .lineLimit(1)
  }

  private var text: Text {
    if board.isWaiting(row.item) { return Text(verbatim: board.words["stale"]) }
    if row.item.step == "download", let arrival = row.item.arrival {
      return Text(verbatim: board.words["arrival"] + " ") + Text(arrival, style: .time)
    }
    // Sans son titre, la demande porte déjà ce mot-là.
    return Text(verbatim: row.card == nil ? "" : board.words[row.item.step])
  }
}

/// La barre, que le téléphone fait glisser seul jusqu'à l'heure prévue : chaque
/// nouvelle du serveur la recale. Sans heure, ou sans nouvelle depuis longtemps,
/// elle s'arrête au dernier pourcentage connu.
private struct Bar: View {
  let board: LiveBoard
  let item: OnyxLiveActivity.Item

  var body: some View {
    Group {
      if !board.isStale, let journey = item.journey(from: board.state.at),
        journey.upperBound > .now
      {
        ProgressView(timerInterval: journey, countsDown: false) {
          EmptyView()
        } currentValueLabel: {
          // iOS y écrirait un décompte, sous la barre.
          EmptyView()
        }
      } else {
        ProgressView(value: Double(min(max(item.progress, 0), 100)), total: 100)
      }
    }
    .progressViewStyle(.linear)
    .tint(LiveStyle.color(of: item.step))
    .accessibilityHidden(true)
  }
}

/// Le parcours : un point par étape, son nom, son heure.
private struct Steps: View {
  let steps: [LiveCard.Step]
  let step: String

  /// L'étape en cours, comptée depuis la fin : « Téléchargée » puis « Prête ».
  private var current: Int {
    switch step {
    case "ready": steps.count
    case "import": steps.count - 1
    default: steps.count - 2
    }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
        VStack(spacing: 2) {
          HStack(spacing: 3) {
            line(visible: index > 0, reached: index <= current)
            Circle().fill(color(index)).frame(width: 8, height: 8)
            line(visible: index < steps.count - 1, reached: index < current)
          }
          Text(verbatim: step.label)
            .font(.system(size: 10, weight: index <= current ? .semibold : .regular))
            .foregroundStyle(.white.opacity(index <= current ? 1 : 0.5))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Text(verbatim: step.at ?? " ").font(.system(size: 10).monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
      }
    }
  }

  private func line(visible: Bool, reached: Bool) -> some View {
    Capsule()
      .fill(reached ? Color.green : Color.white.opacity(0.25))
      .frame(height: 2)
      .opacity(visible ? 1 : 0)
  }

  private func color(_ index: Int) -> Color {
    if index < current { return .green }
    return index == current ? LiveStyle.color(of: step) : .white.opacity(0.3)
  }
}

/// « 42 % », puis une coche verte.
struct Percent: View {
  let step: String
  let percent: Int

  var body: some View {
    switch step {
    case "ready": Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
    case "failed": Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
    default:
      Text(verbatim: "\(percent) %").fontWeight(.bold).foregroundStyle(.white)
        .lineLimit(1).fixedSize()
    }
  }
}

/// La Dynamic Island partagée avec une autre app : il n'y a la place que d'un
/// rond.
struct Ring: View {
  let step: String
  let percent: Int

  var body: some View {
    if step == "ready" || step == "failed" {
      Percent(step: step, percent: percent)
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
