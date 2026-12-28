import AppKit
import TrackerUI
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "App")
  private let singleInstance = SingleInstance()

  /// Nil until this copy is known to be the only one, because creating it opens the user's data.
  private var dependencies: AppDependencies?
  private var mainWindow: MainWindowController?
  private var statusItem: StatusItemController?

  // MARK: - Launching

  func applicationDidFinishLaunching(_ notification: Notification) {
    let policy = LaunchPolicy(
      current: singleInstance.current, others: singleInstance.others(),
      isLoginLaunch: Self.isLoginLaunch)
    switch policy {
    case .run(let opensWindow):
      run(opensWindow: opensWindow)
    case .handOver(let primary, let opensWindow):
      logger.notice("Already running with PID \(primary.pid). Exiting.")
      if opensWindow { singleInstance.requestWindow(from: primary) }
      NSApp.terminate(nil)
    }
  }

  private func run(opensWindow: Bool) {
    let dependencies = AppComposition.makeDependencies()
    self.dependencies = dependencies
    mainWindow = MainWindowController(dependencies: dependencies)
    statusItem = StatusItemController { [weak self] in self?.open($0) }
    singleInstance.onWindowRequest { [weak self] in self?.open(.secondInstance) }

    let tracker = dependencies.tracker
    Task { await tracker.start() }

    if opensWindow { open(.launch) }

    do {
      try LoginItemSetup().runIfNeeded(dependencies.loginItem, appURL: Bundle.main.bundleURL)
    } catch {
      logger.error("Could not turn on start at login. Trying again at the next launch: \(error)")
    }
  }

  /// Only valid while the app is launching.
  private static var isLoginLaunch: Bool {
    guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
    return event.eventID == AEEventID(kAEOpenApplication)
      && event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        == OSType(keyAELaunchedAsLogInItem)
  }

  // MARK: - Window

  /// Every way to open the window ends here.
  func open(_ request: OpenRequest) {
    mainWindow?.show(request.page)
  }

  func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows: Bool
  ) -> Bool {
    open(.reopen)
    return false
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }

  // MARK: - Quitting

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    // T12: when `dependencies` is not nil, return `.terminateLater`, wait for `tracker.stop()`,
    // then call `reply(toApplicationShouldTerminate:)`. A second copy has nothing to save.
    .terminateNow
  }
}
