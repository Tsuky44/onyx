import ActivityKit
import SwiftUI
import WidgetKit

@main
struct OnyxLiveBundle: WidgetBundle {
  var body: some Widget { OnyxLiveWidget() }
}

/// Un téléchargement sur l'écran verrouillé et dans la Dynamic Island. Le
/// serveur le fait avancer par le relais ; rien ici ne va sur le réseau.
struct OnyxLiveWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: OnyxLiveActivity.self) { context in
      LockScreen(context: context)
        .activityBackgroundTint(Color.black.opacity(0.75))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Poster(data: context.attributes.poster, width: 44)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Remaining(context: context).font(.title3.weight(.semibold)).padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 2) {
            Text(context.attributes.title).font(.headline).lineLimit(1)
            Status(context: context).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          Bar(state: context.state).padding(.top, 6)
        }
      } compactLeading: {
        Poster(data: context.attributes.poster, width: 16)
      } compactTrailing: {
        Percent(state: context.state)
      } minimal: {
        Percent(state: context.state).minimumScaleFactor(0.6)
      }
    }
  }
}

private typealias Context = ActivityViewContext<OnyxLiveActivity>

private struct LockScreen: View {
  let context: Context

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        Poster(data: context.attributes.poster, width: 46)
        VStack(alignment: .leading, spacing: 3) {
          Text(context.attributes.title).font(.headline).lineLimit(1)
          Status(context: context).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            .lineLimit(1)
        }
        Spacer(minLength: 8)
        Remaining(context: context).font(.title2.weight(.semibold))
      }
      if !context.attributes.steps.isEmpty { Steps(context: context) }
      Bar(state: context.state)
    }
    .foregroundStyle(.white)
    .padding(16)
  }
}

/// « Prêt vers 21:17 », ou ce qui se passe quand l'heure ne se devine pas.
private struct Status: View {
  let context: Context

  var body: some View {
    let words = context.attributes.words
    if context.isStale, !context.state.isOver, let stale = words["stale"] {
      Text(verbatim: stale)
    } else if context.state.step == "download", let arrival = context.state.arrival,
      let before = words["arrival"]
    {
      Text(verbatim: before + " ") + Text(arrival, style: .time)
    } else {
      Text(verbatim: words[context.state.step] ?? "")
    }
  }
}

/// Le temps qui reste, que le téléphone décompte seul entre deux nouvelles.
private struct Remaining: View {
  let context: Context

  var body: some View {
    if context.state.step == "download", !context.isStale, let arrival = context.state.arrival,
      arrival > .now
    {
      Text(timerInterval: Date.now...arrival, countsDown: true)
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 84, alignment: .trailing)
    } else {
      Percent(state: context.state)
    }
  }
}

private struct Percent: View {
  let state: OnyxLiveActivity.ContentState

  var body: some View {
    switch state.step {
    case "ready": Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
    case "failed": Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
    default:
      Text(verbatim: "\(state.progress) %").monospacedDigit().foregroundStyle(.blue)
        .fontWeight(.semibold)
    }
  }
}

private struct Bar: View {
  let state: OnyxLiveActivity.ContentState

  var body: some View {
    ProgressView(value: Double(state.progress), total: 100)
      .tint(state.step == "ready" ? .green : state.step == "failed" ? .red : .blue)
  }
}

private struct Poster: View {
  let data: Data?
  let width: CGFloat

  var body: some View {
    Group {
      if let image = data.flatMap(UIImage.init(data:)) {
        Image(uiImage: image).resizable().scaledToFill()
      } else {
        Image(systemName: "arrow.down.circle.fill").resizable().scaledToFit()
          .foregroundStyle(.blue)
      }
    }
    .frame(width: width, height: data == nil ? width : width * 1.5)
    .clipShape(RoundedRectangle(cornerRadius: width * 0.16))
    .accessibilityHidden(true)
  }
}

/// Le parcours de la demande : les heures déjà connues au départ, puis l'étape
/// du moment.
private struct Steps: View {
  let context: Context

  /// L'étape en cours, comptée depuis la fin : « Téléchargée » puis « Prête ».
  private var current: Int {
    let last = context.attributes.steps.count - 1
    return switch context.state.step {
    case "ready": last + 1
    case "import": last
    default: last - 1
    }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(Array(context.attributes.steps.enumerated()), id: \.offset) { index, step in
        VStack(spacing: 4) {
          Circle().fill(color(index)).frame(width: 9, height: 9)
          Text(verbatim: step.label)
            .font(.caption2.weight(index <= current ? .semibold : .regular))
            .foregroundStyle(.white.opacity(index <= current ? 1 : 0.5))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          if let at = step.at {
            Text(verbatim: at).font(.caption2.monospacedDigit())
              .foregroundStyle(.white.opacity(0.6))
          }
        }
        .frame(maxWidth: .infinity)
      }
    }
  }

  private func color(_ index: Int) -> Color {
    if index < current { return .green }
    if index > current { return .white.opacity(0.3) }
    return context.state.step == "failed" ? .red : .blue
  }
}
