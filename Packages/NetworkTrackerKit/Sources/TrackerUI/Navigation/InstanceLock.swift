import Darwin
import Foundation

/// Held by the one copy of the app that is allowed to track usage.
///
/// macOS releases the lock when the process ends, also after a crash. Comparing the running
/// copies instead is not reliable: launch dates can be missing, and PIDs are reused.
public final class InstanceLock: Sendable {
  private let descriptor: Int32

  private init(descriptor: Int32) {
    self.descriptor = descriptor
  }

  deinit {
    // The file stays. If it were deleted, two copies could lock two different files.
    close(descriptor)
  }

  /// Returns nil if another copy holds the lock.
  public static func acquire(at url: URL) throws -> InstanceLock? {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    // `O_CLOEXEC`: a child process that inherited the lock would keep it after the app is gone.
    let descriptor = open(
      url.path(percentEncoded: false), O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
    guard descriptor >= 0 else { throw currentError() }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      let error = currentError()
      close(descriptor)
      if error.code == .EWOULDBLOCK { return nil }
      throw error
    }
    return InstanceLock(descriptor: descriptor)
  }

  private static func currentError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }
}
