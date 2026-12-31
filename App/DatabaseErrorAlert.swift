import AppKit

/// Tells the user that the usage history cannot be opened. Never changes the file.
@MainActor
enum DatabaseErrorAlert {
  enum Choice {
    case tryAgain
    case quit
  }

  /// Waits until the user decides.
  static func run(error: any Error, databaseURL: URL) -> Choice {
    let alert = NSAlert()
    alert.alertStyle = .critical
    alert.messageText = "Network Tracker cannot open its usage history"
    alert.informativeText = """
      \(error.localizedDescription)

      File: \(databaseURL.path(percentEncoded: false))

      The app has not deleted or replaced this file. Network usage is not measured until the \
      file can be opened.
      """
    alert.addButton(withTitle: "Try Again")
    alert.addButton(withTitle: "Show in Finder")
    alert.addButton(withTitle: "Quit")
    // The app has no Dock icon, so an alert behind other windows would be hard to find.
    alert.window.level = .floating
    // Otherwise an open alert would stop a logout or shutdown.
    alert.window.preventsApplicationTerminationWhenModal = false

    NSApp.activate(ignoringOtherApps: true)
    while true {
      switch alert.runModal() {
      case .alertFirstButtonReturn: return .tryAgain
      // The alert opens again without activating the app, so that Finder stays usable.
      case .alertSecondButtonReturn: showInFinder(databaseURL)
      default: return .quit
      }
    }
  }

  private static func showInFinder(_ url: URL) {
    if exists(url) {
      NSWorkspace.shared.activateFileViewerSelecting([url])
      return
    }
    // The folder itself can be what is missing.
    var folder = url.deletingLastPathComponent()
    while !exists(folder), folder.pathComponents.count > 1 { folder.deleteLastPathComponent() }
    NSWorkspace.shared.open(folder)
  }

  private static func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }
}
