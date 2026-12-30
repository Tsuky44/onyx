import UIKit

/// L'image d'une étape : le haut de l'affiche en bannière, et le parcours de la
/// demande dessous, comme sur la carte de l'appui long
/// (`NoticeContent/NoticeCard.swift`).
///
/// iOS montre parfois sa propre vue à la place de cette carte, avec la première
/// image jointe en grand. C'était l'affiche entière, sans rien de la demande (vu
/// le 2026-12-30).
enum NoticePicture {
  private static let width: CGFloat = 720
  private static let banner: CGFloat = 420
  private static let height: CGFloat = 556
  private static let background = UIColor(red: 0.082, green: 0.09, blue: 0.098, alpha: 1)

  /// Ce qu'iOS prend pour la vignette : la bannière, sans le parcours.
  static let thumbnail = CGRect(
    x: (1 - banner / width) / 2, y: 0, width: banner / width, height: banner / height)

  /// Nil quand la notification ne suit pas une demande.
  static func draw(poster: Data, steps: [PushNotice.Step]) -> Data? {
    guard !steps.isEmpty, let poster = UIImage(data: poster), poster.size.width > 0 else {
      return nil
    }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let size = CGSize(width: width, height: height)
    return UIGraphicsImageRenderer(size: size, format: format).jpegData(
      withCompressionQuality: 0.85
    ) { context in
      background.setFill()
      context.fill(CGRect(origin: .zero, size: size))
      drawBanner(poster, in: context.cgContext)
      for (index, step) in steps.enumerated() { draw(step, index, of: steps) }
    }
  }

  private static func drawBanner(_ poster: UIImage, in context: CGContext) {
    let area = CGRect(x: 0, y: 0, width: width, height: banner)
    context.saveGState()
    context.clip(to: area)
    let drawn = max(width * poster.size.height / poster.size.width, banner)
    // Un peu sous le bord, où sont les visages.
    poster.draw(in: CGRect(x: 0, y: -(drawn - banner) * 0.18, width: width, height: drawn))
    let colors = [background.withAlphaComponent(0).cgColor, background.cgColor] as CFArray
    if let gradient = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])
    {
      context.drawLinearGradient(
        gradient, start: CGPoint(x: 0, y: banner * 0.55), end: CGPoint(x: 0, y: banner),
        options: [])
    }
    context.restoreGState()
  }

  private static func draw(_ step: PushNotice.Step, _ index: Int, of steps: [PushNotice.Step]) {
    let column = (width - 32) / CGFloat(steps.count)
    let center = CGPoint(x: 16 + column * (CGFloat(index) + 0.5), y: banner + 24)
    if index > 0 {
      (step.state == "done" ? UIColor.systemGreen : UIColor(white: 1, alpha: 0.25)).setFill()
      let line = CGRect(x: center.x - column + 18, y: center.y - 2, width: column - 36, height: 4)
      UIBezierPath(roundedRect: line, cornerRadius: 2).fill()
    }
    color(of: step.state).setFill()
    UIBezierPath(ovalIn: CGRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22)).fill()
    let ahead = step.state == "todo"
    write(
      step.label, at: CGPoint(x: center.x, y: center.y + 22), within: column - 8,
      font: .systemFont(ofSize: 23, weight: ahead ? .regular : .semibold),
      color: UIColor(white: 1, alpha: ahead ? 0.5 : 1))
    write(
      step.at ?? "", at: CGPoint(x: center.x, y: center.y + 54), within: column - 8,
      font: .monospacedDigitSystemFont(ofSize: 22, weight: .regular),
      color: UIColor(white: 1, alpha: 0.6))
  }

  /// Écrit une ligne centrée sur [top], plus petite s'il le faut pour tenir.
  private static func write(
    _ text: String, at top: CGPoint, within limit: CGFloat, font: UIFont, color: UIColor
  ) {
    if text.isEmpty { return }
    let natural = (text as NSString).size(withAttributes: [.font: font]).width
    let fitting = font.withSize(font.pointSize * min(1, limit / max(natural, 1)))
    let attributes: [NSAttributedString.Key: Any] = [.font: fitting, .foregroundColor: color]
    let size = (text as NSString).size(withAttributes: attributes)
    (text as NSString).draw(
      at: CGPoint(x: top.x - size.width / 2, y: top.y), withAttributes: attributes)
  }

  private static func color(of state: String) -> UIColor {
    switch state {
    case "done": .systemGreen
    case "current": .systemBlue
    case "failed": .systemRed
    default: UIColor(white: 1, alpha: 0.3)
    }
  }
}
