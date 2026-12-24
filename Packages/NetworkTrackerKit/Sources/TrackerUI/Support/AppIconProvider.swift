import AppKit
import UniformTypeIdentifiers

/// Stub: returns the generic app icon for every path. T03 implements it.
@MainActor
public final class AppIconProvider {
  public init() {}

  public func icon(forAppPath appPath: String?) -> NSImage {
    NSWorkspace.shared.icon(for: .applicationBundle)
  }
}
