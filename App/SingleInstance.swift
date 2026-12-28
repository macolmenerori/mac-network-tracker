import AppKit
import TrackerUI
import os

/// Makes sure that only one copy of the app runs, and lets the others ask it to open its window.
@MainActor
final class SingleInstance: NSObject {
  private static let windowRequest = Notification.Name(
    "io.github.macolmenerori.NetworkTracker.openMainWindow")
  /// Changing it would let an older version run next to a newer one.
  private static let lockURL = URL.applicationSupportDirectory
    .appending(path: "io.github.macolmenerori.NetworkTracker/instance.lock")

  private let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "SingleInstance")

  /// Kept until the app exits.
  private var lock: InstanceLock?
  private var windowRequestHandler: (() -> Void)?

  /// Returns false if another copy is running.
  ///
  /// This is file work on the main actor, but it is brief, and nothing else may start before it.
  func acquire() -> Bool {
    do {
      lock = try InstanceLock.acquire(at: Self.lockURL)
      return lock != nil
    } catch {
      // Exiting here would leave the user without the app and without an explanation.
      logger.error("Could not check for other running copies: \(error)")
      return true
    }
  }

  func onWindowRequest(_ handler: @escaping () -> Void) {
    windowRequestHandler = handler
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(windowRequested), name: Self.windowRequest, object: nil,
      suspensionBehavior: .deliverImmediately)
  }

  /// Asks the other copy to open its window.
  ///
  /// Opening the app again with `NSWorkspace` could reach this copy instead of the other one.
  func requestWindow() {
    // Without this, macOS may refuse to bring the other copy to the front.
    if let other = otherCopy() { NSApp.yieldActivation(to: other) }
    DistributedNotificationCenter.default().postNotificationName(
      Self.windowRequest, object: nil, userInfo: nil, deliverImmediately: true)
  }

  private func otherCopy() -> NSRunningApplication? {
    guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
      .first { $0 != .current && !$0.isTerminated }
  }

  @objc private func windowRequested() {
    windowRequestHandler?()
  }
}
