import SwiftUI

@main
struct NetworkTrackerApp: App {
  @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

  var body: some Scene {
    // An `App` needs a scene, and this one opens no window at launch. The real window belongs
    // to AppKit, so the standard Settings command, which would open this one, is replaced.
    Settings {
      EmptyView()
    }
    .commands {
      CommandGroup(replacing: .appSettings) {
        Button("Settings…") { appDelegate.open(.openSettings) }
          .keyboardShortcut(",")
      }
    }
  }
}
