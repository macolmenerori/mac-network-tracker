import AppKit
import TrackerUI

/// The menu bar icon and its menu.
@MainActor
final class StatusItemController: NSObject {
  private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let open: (OpenRequest) -> Void

  init(open: @escaping (OpenRequest) -> Void) {
    self.open = open
    super.init()

    guard let button = statusItem.button else { return }
    let image = NSImage(
      systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: "Network Tracker")
    image?.isTemplate = true
    button.image = image
    button.toolTip = "Network Tracker"
    button.setAccessibilityLabel("Network Tracker")
    button.target = self
    button.action = #selector(clicked)
    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
  }

  /// Every click goes through here, so that a quick view can be added in one place.
  @objc private func clicked() {
    let event = NSApp.currentEvent
    let action = StatusItemAction(
      isRightClick: event?.type == .rightMouseUp,
      isControlPressed: event?.modifierFlags.contains(.control) ?? false)
    switch action {
    case .showMenu: showMenu()
    case .openMainWindow: open(.iconClick)
    }
  }

  private func showMenu() {
    // An attached menu also takes the right-clicks, so it is attached only while it is open.
    // `performClick` returns when the menu closes.
    statusItem.menu = makeMenu()
    statusItem.button?.performClick(nil)
    statusItem.menu = nil
  }

  private func makeMenu() -> NSMenu {
    let menu = NSMenu()
    menu.addItem(item("Open app", #selector(openApp)))
    menu.addItem(item("Open settings", #selector(openSettings)))
    menu.addItem(.separator())
    menu.addItem(item("Quit app", #selector(quit)))
    return menu
  }

  private func item(_ title: String, _ action: Selector) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    item.target = self
    return item
  }

  @objc private func openApp() { open(.menuOpenApp) }
  @objc private func openSettings() { open(.openSettings) }
  @objc private func quit() { NSApp.terminate(nil) }
}
