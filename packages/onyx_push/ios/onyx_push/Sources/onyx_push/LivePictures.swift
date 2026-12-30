import UIKit

/// Les images d'une demande, taillées pour l'activité en direct.
///
/// iOS peut refuser d'afficher une activité dont une image dépasse la place
/// qu'elle occupe : la plus grande tient dans les 223 points de la Dynamic
/// Island (`LiveCardView`).
enum LivePictures {
  private static let wide = CGSize(width: 660, height: 372)
  private static let small = CGSize(width: 120, height: 180)

  /// Va chercher et range ce qui manque. Une image paysage que le réseau n'a pas
  /// rendue se redemande la fois suivante ; un titre qui n'en a pas prend le haut
  /// de son affiche.
  static func fetch(poster: URL?, backdrop: URL?, id: String, on shelf: LiveShelf) async {
    if shelf.hasPictures(id) { return }
    async let landscape = load(backdrop)
    let portrait = await load(poster)
    if let portrait { shelve(portrait, as: .thumb, id: id, on: shelf) }
    if let wide = await landscape ?? (backdrop == nil ? portrait : nil) {
      shelve(wide, as: .wide, id: id, on: shelf)
    }
  }

  private static func load(_ url: URL?) async -> Data? {
    guard let url else { return nil }
    return await PushPoster.load(url)
  }

  private static func shelve(
    _ data: Data, as kind: LiveShelf.Picture, id: String, on shelf: LiveShelf
  ) {
    guard shelf.picture(kind, id) == nil, let image = UIImage(data: data) else { return }
    let picture = cut(image, to: kind == .wide ? wide : small, skipping: 0.18)
    guard let jpeg = picture.jpegData(compressionQuality: 0.75) else { return }
    do {
      try shelf.save(jpeg, as: kind, id: id)
    } catch {
      // La carte s'affiche sans elle.
      NSLog("OnyxPush: image non rangée")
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
