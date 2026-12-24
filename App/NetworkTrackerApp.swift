import SwiftUI

@main
struct NetworkTrackerApp: App {
  @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

  var body: some Scene {
    // An `App` needs a scene, and this one opens no window at launch. The real window belongs
    // to AppKit, and the standard Settings command is removed because it would open this one.
    Settings {
      EmptyView()
    }
    .commands {
      CommandGroup(replacing: .appSettings) {}
    }
  }
}
