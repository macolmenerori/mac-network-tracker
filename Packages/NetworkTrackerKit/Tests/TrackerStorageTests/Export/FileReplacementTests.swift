import Foundation
import Testing

@testable import TrackerStorage

struct FileReplacementTests {
  private struct TestError: Error {}

  private let folder: TemporaryFolder
  private var target: URL { folder.url.appending(path: "usage.csv") }

  init() throws { folder = try TemporaryFolder() }

  @Test func createsAFile() async throws {
    let temporary = try await write("new")
    #expect(try readText(target) == "new")
    try expectOnlyTarget(temporary)
  }

  @Test func replacesAFile() async throws {
    try Data("a longer old text".utf8).write(to: target)
    let temporary = try await write("new")
    #expect(try readText(target) == "new")
    try expectOnlyTarget(temporary)
  }

  @Test func replacesTheFileBehindASymbolicLink() async throws {
    let link = folder.url.appending(path: "link.csv")
    try Data("old".utf8).write(to: target)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    try await FileReplacement.replaceFile(at: link) { try $0.write(contentsOf: Data("new".utf8)) }
    #expect(try readText(target) == "new")
    let path = link.path(percentEncoded: false)
    #expect(throws: Never.self) {
      try FileManager.default.destinationOfSymbolicLink(atPath: path)
    }
  }

  @Test(arguments: [true, false])
  func anErrorChangesNothing(targetExists: Bool) async throws {
    if targetExists { try Data("old".utf8).write(to: target) }
    var temporary: URL?
    await #expect(throws: TestError.self) {
      try await FileReplacement.replaceFile(at: target) { file in
        temporary = try path(of: file)
        try file.write(contentsOf: Data("half".utf8))
        throw TestError()
      }
    }
    try expectUnchanged(targetExists: targetExists, try #require(temporary))
  }

  @Test(arguments: [true, false])
  func aCancellationChangesNothing(targetExists: Bool) async throws {
    if targetExists { try Data("old".utf8).write(to: target) }
    let target = target
    let temporary = await Task { () -> URL? in
      var temporary: URL?
      await #expect(throws: CancellationError.self) {
        try await FileReplacement.replaceFile(at: target) { file in
          temporary = try path(of: file)
          try file.write(contentsOf: Data("half".utf8))
          withUnsafeCurrentTask { $0?.cancel() }
        }
      }
      return temporary
    }.value
    try expectUnchanged(targetExists: targetExists, try #require(temporary))
  }

  @Test func refusesToReplaceAFolder() async throws {
    let inside = target.appending(path: "precious.txt")
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try Data("keep".utf8).write(to: inside)
    await #expect(throws: CocoaError.self) { try await write("new") }
    #expect(try readText(inside) == "keep")
  }

  @Test func failsWhenTheFolderDoesNotExist() async throws {
    let missing = folder.url.appending(path: "missing/usage.csv")
    await #expect(throws: CocoaError.self) {
      try await FileReplacement.replaceFile(at: missing) { _ in }
    }
    #expect(try folder.contents().isEmpty)
  }

  /// Returns where the temporary file was.
  @discardableResult
  private func write(_ text: String) async throws -> URL {
    var temporary: URL?
    try await FileReplacement.replaceFile(at: target) { file in
      temporary = try path(of: file)
      try file.write(contentsOf: Data(text.utf8))
    }
    return try #require(temporary)
  }

  private func expectOnlyTarget(_ temporary: URL) throws {
    #expect(try folder.contents() == ["usage.csv"])
    expectRemoved(temporary)
  }

  private func expectUnchanged(targetExists: Bool, _ temporary: URL) throws {
    #expect(try folder.contents() == (targetExists ? ["usage.csv"] : []))
    if targetExists { #expect(try readText(target) == "old") }
    expectRemoved(temporary)
  }

  private func expectRemoved(_ temporary: URL) {
    let folder = temporary.deletingLastPathComponent().path(percentEncoded: false)
    #expect(!FileManager.default.fileExists(atPath: folder))
  }
}

/// The path of an open file.
private func path(of file: FileHandle) throws -> URL {
  var buffer = [UInt8](repeating: 0, count: Int(PATH_MAX))
  guard fcntl(file.fileDescriptor, F_GETPATH, &buffer) == 0 else {
    throw CocoaError(.fileReadUnknown)
  }
  return URL(filePath: String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self))
}
