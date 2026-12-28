import AppKit
import TrackerUI

/// Finds other running copies of the app and lets them ask this one to open its window.
@MainActor
final class SingleInstance: NSObject {
  private static let windowRequest = Notification.Name(
    "io.github.macolmenerori.NetworkTracker.openMainWindow")

  private var windowRequestHandler: (() -> Void)?

  var current: AppInstance { AppInstance(.current) }

  func others() -> [AppInstance] {
    guard let bundleID = Bundle.main.bundleIdentifier else { return [] }
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
      .filter { $0 != .current && !$0.isTerminated }
      .map(AppInstance.init)
  }

  func onWindowRequest(_ handler: @escaping () -> Void) {
    windowRequestHandler = handler
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(windowRequested), name: Self.windowRequest, object: nil,
      suspensionBehavior: .deliverImmediately)
  }

  /// Opening the app again with `NSWorkspace` could reach this copy instead of the other one.
  func requestWindow(from instance: AppInstance) {
    // Without this, macOS may refuse to bring the other copy to the front.
    if let app = NSRunningApplication(processIdentifier: instance.pid) {
      NSApp.yieldActivation(to: app)
    }
    DistributedNotificationCenter.default().postNotificationName(
      Self.windowRequest, object: nil, userInfo: nil, deliverImmediately: true)
  }

  @objc private func windowRequested() {
    windowRequestHandler?()
  }
}

extension AppInstance {
  fileprivate init(_ app: NSRunningApplication) {
    self.init(pid: app.processIdentifier, launchDate: app.launchDate)
  }
}
