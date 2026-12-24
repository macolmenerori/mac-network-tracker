import Foundation

public struct AppIdentity: Sendable, Hashable, Codable {
  public var bundleID: String?
  public var name: String
  public var path: String

  public init(bundleID: String?, name: String, path: String) {
    self.bundleID = bundleID
    self.name = name
    self.path = path
  }
}

public struct ProcessIdentity: Sendable, Hashable, Codable {
  /// Stable across launches and app updates. See "Process identity".
  public var key: String
  public var processName: String
  public var executablePath: String?
  public var app: AppIdentity?

  /// Processes with the same group key share one row in the list.
  public var groupKey: String {
    guard let app else { return key }
    return "app:\(app.bundleID ?? app.path)"
  }

  public var groupName: String { app?.name ?? processName }

  public init(key: String, processName: String, executablePath: String?, app: AppIdentity?) {
    self.key = key
    self.processName = processName
    self.executablePath = executablePath
    self.app = app
  }
}

public protocol ProcessIdentifying: Sendable {
  /// Never fails: falls back to the nettop name. Does not cache by PID.
  func identity(pid: Int32, nettopName: String) async -> ProcessIdentity
}
