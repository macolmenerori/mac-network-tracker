import AppKit
import TrackerUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let dependencies = AppComposition.makeDependencies()

  func applicationDidFinishLaunching(_ notification: Notification) {
    let tracker = dependencies.tracker
    Task { await tracker.start() }
  }
}
