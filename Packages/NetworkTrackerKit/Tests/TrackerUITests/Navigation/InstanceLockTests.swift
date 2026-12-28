import Foundation
import Testing
import TrackerUI

final class InstanceLockTests {
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "InstanceLockTests-\(UUID().uuidString)", directoryHint: .isDirectory)
  /// Its folders do not exist yet, as on the first launch.
  private var url: URL { folder.appending(path: "new/folder/instance.lock") }

  deinit {
    try? FileManager.default.removeItem(at: folder)
  }

  @Test func onlyOneCopyGetsTheLock() throws {
    let first = try InstanceLock.acquire(at: url)
    try withExtendedLifetime(first) {
      #expect(first != nil)
      let second = try InstanceLock.acquire(at: url)
      #expect(second == nil)
      // A refused copy must not weaken the lock.
      let third = try InstanceLock.acquire(at: url)
      #expect(third == nil)
    }
  }

  @Test func theNextCopyGetsTheLockAfterTheFirstIsGone() throws {
    var first = try InstanceLock.acquire(at: url)
    #expect(first != nil)
    first = nil
    // The file is still there, as after a crash.
    #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    let next = try InstanceLock.acquire(at: url)
    #expect(next != nil)
  }

  @Test func anUnusablePathIsAnErrorAndNotAnotherCopy() throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    #expect(throws: POSIXError.self) { try InstanceLock.acquire(at: url) }
  }
}
