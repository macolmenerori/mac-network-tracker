import Foundation

/// A running copy of the app.
public struct AppInstance: Sendable, Hashable {
  public var pid: Int32
  /// Nil if the copy was not started through Launch Services.
  public var launchDate: Date?

  public init(pid: Int32, launchDate: Date?) {
    self.pid = pid
    self.launchDate = launchDate
  }
}

/// What the app does when it starts.
public enum LaunchPolicy: Sendable, Hashable {
  /// The only copy: track usage.
  case run(opensWindow: Bool)
  /// Another copy is already tracking: exit before touching any data.
  case handOver(to: AppInstance, opensWindow: Bool)

  public init(current: AppInstance, others: [AppInstance], isLoginLaunch: Bool) {
    // Every copy picks the same one, so two simultaneous launches never both exit.
    let primary = others.reduce(current) { $1.precedes($0) ? $1 : $0 }
    self =
      primary.pid == current.pid
      ? .run(opensWindow: !isLoginLaunch)
      : .handOver(to: primary, opensWindow: !isLoginLaunch)
  }
}

extension AppInstance {
  fileprivate func precedes(_ other: AppInstance) -> Bool {
    (launchDate ?? .distantFuture, pid) < (other.launchDate ?? .distantFuture, other.pid)
  }
}
