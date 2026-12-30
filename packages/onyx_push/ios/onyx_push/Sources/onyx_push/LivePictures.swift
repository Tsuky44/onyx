import UIKit

/// L'affiche d'une demande, taillée pour l'activité en direct.
///
/// iOS peut refuser d'afficher une activité dont une image dépasse la place
/// qu'elle occupe : les deux tailles restent en dessous de l'écran le plus petit.
enum LivePictures {
  private static let banner = CGSize(width: 720, height: 312)
  private static let thumb = CGSize(width: 120, height: 180)

  /// Range l'affiche si elle ne l'est pas déjà.
  static func shelve(_ poster: Data, id: String, on shelf: LiveShelf) {
    guard !shelf.hasPictures(id), let image = UIImage(data: poster) else { return }
    do {
      for (kind, size) in [(LiveShelf.Picture.banner, banner), (.thumb, thumb)] {
        guard let data = cut(image, to: size).jpegData(compressionQuality: 0.75) else { return }
        try shelf.save(data, as: kind, id: id)
      }
    } catch {
      // La carte s'affiche sans elle.
      NSLog("OnyxPush: affiche non rangée")
    }
  }

  /// Remplit [size] à partir du haut, où sont les visages.
  private static func cut(_ image: UIImage, to size: CGSize) -> UIImage {
    let scale = max(size.width / image.size.width, size.height / image.size.height)
    let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let spare = drawn.height - size.height
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(
        in: CGRect(
          origin: CGPoint(x: (size.width - drawn.width) / 2, y: -spare * 0.18), size: drawn))
    }
  }
}
