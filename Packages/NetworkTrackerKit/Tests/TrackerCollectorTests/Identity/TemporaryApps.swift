import Foundation

/// A temporary folder for app bundles. Deleted with the object.
final class TemporaryApps {
  let folder: URL

  init() throws {
    folder = FileManager.default.temporaryDirectory
      .appending(path: "IdentityTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  func path(_ relativePath: String) -> String {
    folder.appending(path: relativePath).path(percentEncoded: false)
  }

  /// Writes an `Info.plist` and returns the path of the app.
  @discardableResult
  func add(
    _ app: String, infoPlist: String = "Contents/Info.plist", info: [String: String]
  ) throws -> String {
    let file = URL(filePath: path("\(app)/\(infoPlist)"))
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
      .write(to: file)
    return path(app)
  }
}
