import AetherEngine
import Foundation

/// Le début du prochain épisode, gardé en mémoire pendant le générique.
///
/// Des octets seulement : ni second moteur, ni décodeur, ni session audio. Le
/// moteur les range sous leur URL exacte et la première ouverture de cette URL
/// les prend. Il renonce de lui-même si le serveur ne lui laisse pas de
/// requête libre : la lecture en cours passe d'abord.
///
/// Une seule URL à la fois. Le moteur ne sait rendre que tout ce qu'il garde :
/// l'épisode qu'on quitte, qui rend le sien en se fermant, emporterait celui
/// d'après sans ce registre.
///
/// Touché depuis le thread principal seulement, par `PlayerHost`.
final class SourcePreload {
  private var current: (url: String, task: Task<Void, Never>)?

  func start(_ url: String, source: URL, headBytes: Int) {
    drop()
    let task = Task.detached(priority: .utility) {
      _ = await AetherEngine.prewarm(url: source, byteBudget: headBytes)
    }
    current = (url, task)
  }

  func cancel(_ url: String) {
    guard current?.url == url else { return }
    drop()
  }

  private func drop() {
    guard let held = current else { return }
    current = nil
    held.task.cancel()
    AetherEngine.discardPrewarmedSources()
  }
}
