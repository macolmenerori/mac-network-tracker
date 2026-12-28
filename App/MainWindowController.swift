import AppKit
import SwiftUI
import TrackerUI

/// The app's only window. Its content exists only while the window is open.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
  /// Changing it loses the window position that users already have.
  private static let frameName = "MainWindow"

  private static let minimumSize = NSSize(width: 360, height: 420)

  private let dependencies: AppDependencies
  private lazy var window = makeWindow()
  private var hasContent = false

  init(dependencies: AppDependencies) {
    self.dependencies = dependencies
  }

  func show(_ page: AppPage) {
    dependencies.navigation.page = page
    if !hasContent {
      let content = NSHostingView(rootView: RootView(dependencies: dependencies))
      // The window decides the size. Otherwise a page could resize it or its limits.
      content.sizingOptions = []
      // With Auto Layout, which this view uses, the window ignores its own minimum size.
      NSLayoutConstraint.activate([
        content.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumSize.width),
        content.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumSize.height),
      ])
      window.contentView = content
      hasContent = true
    }
    if window.isMiniaturized { window.deminiaturize(nil) }
    // `activate()` is only a request, and macOS refuses it after a right-click on the icon.
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    // Ends the page's drawing and its subscriptions.
    window.contentView = nil
    hasContent = false
  }

  private func makeWindow() -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 600),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered, defer: true)
    window.title = "Network Tracker"
    window.isReleasedWhenClosed = false
    // Removes the tab commands from the menu. There is only one window.
    window.tabbingMode = .disallowed
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.delegate = self
    if !window.setFrameUsingName(Self.frameName) { window.center() }
    window.setFrameAutosaveName(Self.frameName)
    return window
  }
}
