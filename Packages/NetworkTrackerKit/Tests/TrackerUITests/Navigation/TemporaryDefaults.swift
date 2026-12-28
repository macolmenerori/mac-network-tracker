import Foundation
import Testing

/// Empty settings that are deleted together with this object.
///
/// The suite is a file path. With a plain name, macOS leaves an empty file in
/// `~/Library/Preferences`, even after the suite is removed.
final class TemporaryDefaults {
  let defaults: UserDefaults
  private let folder: URL

  init() throws {
    folder = FileManager.default.temporaryDirectory
      .appending(path: "TemporaryDefaults-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let suite = folder.appending(path: "settings").path(percentEncoded: false)
    defaults = try #require(UserDefaults(suiteName: suite))
  }

  deinit {
    try? FileManager.default.removeItem(at: folder)
  }
}
