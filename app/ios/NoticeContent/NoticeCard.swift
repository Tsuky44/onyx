import SwiftUI

/// La carte de l'appui long. Les couleurs sont celles de l'app, sombre quel que
/// soit le réglage du téléphone.
struct NoticeCard: View {
  let title: String
  let message: String
  let age: String
  let poster: UIImage?
  /// L'affiche se charge : sa place est gardée, le texte ne sautera pas.
  let posterIsComing: Bool
  let steps: [PushNotice.Step]
  let facts: [PushNotice.Fact]
  let progress: Int?

  private static let background = Color(red: 0.082, green: 0.09, blue: 0.098)

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if poster != nil || posterIsComing {
        Color.clear
          .frame(height: 230)
          .overlay(alignment: .top) {
            if let poster { Image(uiImage: poster).resizable().scaledToFill() }
          }
          .clipped()
          .overlay {
            LinearGradient(
              stops: [
                .init(color: .black.opacity(0.7), location: 0),
                .init(color: .black.opacity(0), location: 0.28),
                .init(color: Self.background.opacity(0), location: 0.6),
                .init(color: Self.background, location: 1),
              ], startPoint: .top, endPoint: .bottom)
          }
          .accessibilityHidden(true)
          .overlay(alignment: .top) { header }
      } else {
        header
      }
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.title3.bold()).foregroundStyle(.white)
          Text(message).font(.subheadline).foregroundStyle(.white.opacity(0.9))
        }
        if !steps.isEmpty { StepRow(steps: steps) }
        if let progress { ProgressRow(percent: progress) }
        if !facts.isEmpty { factRows }
      }
      .padding([.horizontal, .bottom], 16)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Self.background)
    .environment(\.colorScheme, .dark)
  }

  /// iOS cache le sien avec le texte d'origine : la carte dit de qui elle vient.
  private var header: some View {
    HStack(spacing: 8) {
      Image(systemName: "play.circle")
        .font(.system(size: 13, weight: .medium))
        .frame(width: 22, height: 22)
        .background(.black, in: RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
      Text(verbatim: "Onyx").fontWeight(.semibold)
      Spacer(minLength: 8)
      Text(age)
    }
    .font(.subheadline)
    .foregroundStyle(.white)
    .padding(14)
  }

  private var factRows: some View {
    VStack(spacing: 0) {
      ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
        Divider().overlay(.white.opacity(0.08))
        HStack(alignment: .firstTextBaseline) {
          Text(fact.label).foregroundStyle(.white.opacity(0.6))
          Spacer(minLength: 16)
          Text(fact.value).fontWeight(.semibold).foregroundStyle(.white)
            .multilineTextAlignment(.trailing)
        }
        .font(.footnote)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
      }
    }
  }
}

/// Le parcours : un point par étape, son nom, son heure.
private struct StepRow: View {
  let steps: [PushNotice.Step]

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
        VStack(spacing: 5) {
          HStack(spacing: 4) {
            line(visible: index > 0, reached: step.state == "done")
            Circle().fill(color(step.state)).frame(width: 11, height: 11)
            line(
              visible: index < steps.count - 1,
              reached: index < steps.count - 1 && steps[index + 1].state == "done")
          }
          Text(step.label)
            .font(.caption2.weight(step.state == "todo" ? .regular : .semibold))
            .foregroundStyle(.white.opacity(step.state == "todo" ? 0.5 : 1))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Text(step.at ?? " ").font(.caption2.monospacedDigit())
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
      .frame(height: 2.5)
      .opacity(visible ? 1 : 0)
  }

  private func color(_ state: String) -> Color {
    switch state {
    case "done": .green
    case "current": .blue
    case "failed": .red
    default: .white.opacity(0.3)
    }
  }
}

private struct ProgressRow: View {
  let percent: Int

  var body: some View {
    HStack(spacing: 12) {
      ProgressView(value: Double(percent), total: 100).tint(.blue)
      Text(verbatim: "\(percent) %").font(.footnote.monospacedDigit().bold())
        .foregroundStyle(.white)
    }
  }
}
