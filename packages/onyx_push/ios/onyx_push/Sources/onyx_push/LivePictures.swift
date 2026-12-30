import UIKit

/// L'affiche d'une demande, taillée pour l'activité en direct.
///
/// iOS peut refuser d'afficher une activité dont une image dépasse la place
/// qu'elle occupe : les deux tailles restent en dessous de l'écran le plus petit.
enum LivePictures {
  private static let wide = CGSize(width: 720, height: 312)
  private static let small = CGSize(width: 120, height: 180)

  /// Range l'affiche si elle ne l'est pas déjà.
  static func shelve(_ poster: Data, id: String, on shelf: LiveShelf) {
    guard !shelf.hasPictures(id), let image = UIImage(data: poster) else { return }
    do {
      for kind in LiveShelf.Picture.allCases {
        let picture =
          switch kind {
          case .banner: cut(image, to: wide, skipping: 0.18)
          case .island: cut(image, to: wide, skipping: 0)
          case .thumb: cut(image, to: small, skipping: 0.18)
          }
        guard let data = picture.jpegData(compressionQuality: 0.75) else { return }
        try shelf.save(data, as: kind, id: id)
      }
    } catch {
      // La carte s'affiche sans elle.
      NSLog("OnyxPush: affiche non rangée")
    }
  }

  /// Remplit [size] à partir du haut, où sont les visages. [skipping] : la part de
  /// ce qui dépasse à laisser au-dessus.
  private static func cut(_ image: UIImage, to size: CGSize, skipping: CGFloat) -> UIImage {
    let scale = max(size.width / image.size.width, size.height / image.size.height)
    let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let spare = drawn.height - size.height
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(
        in: CGRect(
          origin: CGPoint(x: (size.width - drawn.width) / 2, y: -spare * skipping), size: drawn))
    }
  }
}
