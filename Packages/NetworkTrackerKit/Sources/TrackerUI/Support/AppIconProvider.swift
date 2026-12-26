import AppKit
import UniformTypeIdentifiers

@MainActor
public final class AppIconProvider {
  /// Apps that do not exist are left out, so that a reinstalled app gets its icon back.
  private var iconsByPath: [String: NSImage] = [:]
  private lazy var processIcon = NSWorkspace.shared.icon(for: .unixExecutable)
  private lazy var missingAppIcon = NSWorkspace.shared.icon(for: .applicationBundle)

  public init() {}

  /// The app's icon, or a generic one for `nil` (not an app) and for apps that no longer exist.
  public func icon(forAppPath appPath: String?) -> NSImage {
    guard let appPath else { return processIcon }
    if let icon = iconsByPath[appPath] { return icon }
    // `icon(forFile:)` returns a blank document for a missing file, not a blank app.
    guard FileManager.default.fileExists(atPath: appPath) else { return missingAppIcon }
    let icon = NSWorkspace.shared.icon(forFile: appPath)
    iconsByPath[appPath] = icon
    return icon
  }
}
