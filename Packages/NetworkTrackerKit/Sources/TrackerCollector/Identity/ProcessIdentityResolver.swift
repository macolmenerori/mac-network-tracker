import Darwin
import Synchronization
import TrackerCore

public final class ProcessIdentityResolver: ProcessIdentifying {
  private let executablePath: @Sendable (pid_t) -> String?
  private let responsiblePID: @Sendable (pid_t) -> pid_t?
  /// By bundle path. PIDs are reused, so nothing is cached by PID.
  private let appDetails = Mutex<[String: AppBundleDetails]>([:])

  public convenience init() {
    self.init(executablePath: ProcessLookup.executablePath, responsiblePID: ProcessLookup.owner)
  }

  /// Lets tests describe processes that do not exist.
  init(
    executablePath: @escaping @Sendable (pid_t) -> String?,
    responsiblePID: @escaping @Sendable (pid_t) -> pid_t?
  ) {
    self.executablePath = executablePath
    self.responsiblePID = responsiblePID
  }

  public func identity(pid: Int32, nettopName: String) async -> ProcessIdentity {
    let path = executablePath(pid)
    var ownerPath: String?
    if let path, IdentityRules.isWebKitProcess(executablePath: path) {
      ownerPath = responsiblePID(pid).flatMap(executablePath)
    }
    return IdentityRules.identity(
      nettopName: nettopName, executablePath: path, ownerPath: ownerPath, details: details)
  }

  private func details(ofAppAt path: String) -> AppBundleDetails? {
    if let cached = appDetails.withLock({ $0[path] }) { return cached }
    // A failed read is not remembered: the app may be in the middle of an update.
    guard let details = AppBundleReader.details(ofAppAt: path) else { return nil }
    appDetails.withLock { $0[path] = details }
    return details
  }
}

enum ProcessLookup {
  /// Works without root for processes of every user. Fails for the kernel (PID 0) and for
  /// processes that have exited.
  static func executablePath(of pid: pid_t) -> String? {
    // PROC_PIDPATHINFO_MAXSIZE, which Swift does not import.
    var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
  }

  private typealias ResponsiblePIDFunction = @Sendable @convention(c) (pid_t) -> pid_t

  /// Private, but there is no public way to learn which app a WebKit process works for. Looked up
  /// by name, so that the app still starts if a macOS update removes it.
  private static let responsiblePIDFunction: ResponsiblePIDFunction? = {
    let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let symbol = dlsym(defaultHandle, "responsibility_get_pid_responsible_for_pid") else {
      return nil
    }
    return unsafeBitCast(symbol, to: ResponsiblePIDFunction.self)
  }()

  /// The process that macOS holds responsible for `pid`, or nil if it is unknown or `pid` itself.
  static func owner(of pid: pid_t) -> pid_t? {
    guard let owner = responsiblePIDFunction?(pid), owner > 0, owner != pid else { return nil }
    return owner
  }
}
