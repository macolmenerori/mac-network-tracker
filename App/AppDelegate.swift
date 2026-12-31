import AppKit
import TrackerCore
import TrackerUI
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  /// macOS allows 30 s, but a save that takes this long will probably not finish at all.
  private static let sleepDelayLimit: DispatchTimeInterval = .seconds(2)
  private static let quitDelayLimit: Duration = .seconds(5)

  private let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "App")
  private let singleInstance = SingleInstance()

  /// Nil until this copy is known to be the only one and the database is open.
  private var dependencies: AppDependencies?
  private var mainWindow: MainWindowController?
  /// The newest request that arrived before the window could be created.
  private var pendingRequest: OpenRequest?
  private var statusItem: StatusItemController?
  /// Kept until the app exits.
  private var trackingActivity: (any NSObjectProtocol)?
  private var isStopping = false

  // MARK: - Launching

  func applicationDidFinishLaunching(_ notification: Notification) {
    let policy = LaunchPolicy(
      isOnlyInstance: singleInstance.acquire(), isLoginLaunch: Self.isLoginLaunch)
    switch policy {
    case .run(let opensWindow):
      // Opening the database can take a while, and the user can ask for the window meanwhile.
      singleInstance.onWindowRequest { [weak self] in self?.open(.secondInstance) }
      if opensWindow { open(.launch) }
      Task {
        guard let dependencies = await openDependencies() else {
          NSApp.terminate(nil)
          return
        }
        run(dependencies)
      }
    case .handOver(let opensWindow):
      logger.notice("Another copy is already running. Exiting.")
      if opensWindow { singleInstance.requestWindow() }
      NSApp.terminate(nil)
    }
  }

  /// Tries until the database opens. Returns nil if the user prefers to quit.
  private func openDependencies() async -> AppDependencies? {
    while true {
      do {
        return try await AppComposition.makeDependencies()
      } catch {
        logger.error("Could not open the database: \(error)")
        let choice = DatabaseErrorAlert.run(
          error: error, databaseURL: AppComposition.databaseURL)
        if choice == .quit { return nil }
      }
    }
  }

  private func run(_ dependencies: AppDependencies) {
    self.dependencies = dependencies
    mainWindow = MainWindowController(dependencies: dependencies)
    statusItem = StatusItemController { [weak self] in self?.open($0) }

    startTracking(with: dependencies.tracker)

    if let pendingRequest { open(pendingRequest) }
    pendingRequest = nil

    do {
      try LoginItemSetup().runIfNeeded(dependencies.loginItem, appURL: Bundle.main.bundleURL)
    } catch {
      logger.error("Could not turn on start at login. Trying again at the next launch: \(error)")
    }
  }

  private func startTracking(with tracker: any UsageTracking) {
    // Without this, App Nap would delay the samples while no window is open. The Mac may still
    // sleep.
    trackingActivity = ProcessInfo.processInfo.beginActivity(
      options: .userInitiatedAllowingIdleSystemSleep, reason: "Measuring network usage")
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    Task { await tracker.start() }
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
    guard let mainWindow else {
      pendingRequest = request
      return
    }
    mainWindow.show(request.page)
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

  // MARK: - Sleeping

  /// Saves before the Mac sleeps, because the battery can run out during sleep.
  @objc private func willSleep() {
    guard let tracker = dependencies?.tracker else { return }
    // The Mac may sleep as soon as this method returns, so it has to block. The save does not
    // need the main actor, so it can finish meanwhile.
    let finished = DispatchSemaphore(value: 0)
    Task.detached { [logger] in
      do {
        try await tracker.save()
        logger.notice("Saved before sleep")
      } catch {
        logger.error("Could not save before sleep: \(error)")
      }
      finished.signal()
    }
    if finished.wait(timeout: .now() + Self.sleepDelayLimit) == .timedOut {
      logger.error("Saving before sleep took too long")
    }
  }

  // MARK: - Quitting

  /// macOS also calls this at logout and shutdown.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    // A second copy, or one that could not open the database, has nothing to save.
    guard let tracker = dependencies?.tracker else { return .terminateNow }
    if !isStopping {
      isStopping = true
      Task {
        if await Self.stop(tracker, within: Self.quitDelayLimit) {
          logger.notice("Tracking stopped")
        } else {
          logger.error("Stopping took too long. Usage since the last save may be lost.")
        }
        sender.reply(toApplicationShouldTerminate: true)
      }
    }
    return .terminateLater
  }

  /// Returns false if the limit passed first.
  private nonisolated static func stop(
    _ tracker: any UsageTracking, within limit: Duration
  ) async -> Bool {
    // Not a task group: it would wait for `stop()` even after the limit.
    let (results, continuation) = AsyncStream<Bool>.makeStream()
    Task {
      await tracker.stop()
      continuation.yield(true)
    }
    Task {
      try? await Task.sleep(for: limit)
      continuation.yield(false)
    }
    return await results.first { _ in true } ?? false
  }
}
