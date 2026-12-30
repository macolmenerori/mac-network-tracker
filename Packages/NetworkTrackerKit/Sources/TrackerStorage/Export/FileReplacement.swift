import Foundation
import os

enum FileReplacement {
  private static let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "Export")

  /// Creates or replaces the file at `url` with what `write` writes. After an error or a
  /// cancellation, everything is as it was before.
  static func replaceFile(at url: URL, write: (FileHandle) async throws -> Void) async throws {
    // `replaceItemAt` cannot replace a symbolic link.
    let target = url.resolvingSymlinksInPath()
    try refuseFolder(at: target)

    // The system chooses a folder on the same volume, which the swap needs. A file next to the
    // target could need the user's permission: the save panel only allows the chosen file.
    let folder = try FileManager.default.url(
      for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
    defer { remove(folder) }

    let temporary = folder.appending(path: target.lastPathComponent)
    try Data().write(to: temporary, options: .withoutOverwriting)
    let file = try FileHandle(forWritingTo: temporary)
    do {
      try await write(file)
      try file.synchronize()
    } catch {
      try? file.close()
      throw error
    }
    try file.close()

    // An `AsyncStream` ends without an error when its consumer is cancelled, so `write` can
    // return normally with only a part of the data.
    try Task.checkCancellation()
    _ = try FileManager.default.replaceItemAt(target, withItemAt: temporary)
  }

  /// `replaceItemAt` would replace a folder too, and delete everything in it.
  private static func refuseFolder(at url: URL) throws {
    var isFolder: ObjCBool = false
    let exists = FileManager.default.fileExists(
      atPath: url.path(percentEncoded: false), isDirectory: &isFolder)
    if exists, isFolder.boolValue {
      throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: url])
    }
  }

  private static func remove(_ folder: URL) {
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      logger.error("Could not remove the temporary export folder: \(error)")
    }
  }
}
