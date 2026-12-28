import Foundation
import TrackerCore

/// Turns on start at login once, on the first launch from `/Applications`.
@MainActor
public struct LoginItemSetup {
  /// Changing it would turn start at login on again for users who turned it off.
  private static let doneKey = "didSetUpLoginItem"

  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public var isDone: Bool { defaults.bool(forKey: Self.doneKey) }

  /// Call it after every change made by the user, so that their choice is never overridden.
  public func markDone() {
    defaults.set(true, forKey: Self.doneKey)
  }

  /// After an error, the next launch tries again.
  public func runIfNeeded(_ loginItem: any LoginItemManaging, appURL: URL) throws {
    guard !isDone, Self.isInApplicationsFolder(appURL) else { return }
    switch loginItem.status {
    case .enabled, .requiresApproval:
      break
    case .disabled, .unavailable:
      try loginItem.setEnabled(true)
    }
    markDone()
  }

  private static func isInApplicationsFolder(_ appURL: URL) -> Bool {
    appURL.standardizedFileURL.path(percentEncoded: false).hasPrefix("/Applications/")
  }
}
