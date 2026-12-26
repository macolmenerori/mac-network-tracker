import Foundation

/// What an app's `Info.plist` says about it.
struct AppBundleDetails: Sendable, Hashable {
  var bundleID: String?
  var name: String
}

enum AppBundleReader {
  /// Mac apps, iPhone and iPad apps installed on a Mac, and iPhone bundles without a wrapper.
  private static let infoPlistPaths = [
    "Contents/Info.plist", "WrappedBundle/Info.plist", "Info.plist",
  ]

  /// Returns nil if no `Info.plist` can be read.
  ///
  /// Does not use `Bundle`, which keeps its own cache and would return old details.
  static func details(ofAppAt path: String) -> AppBundleDetails? {
    let app = URL(filePath: path, directoryHint: .isDirectory)
    for infoPlistPath in infoPlistPaths {
      guard
        let data = try? Data(contentsOf: app.appending(path: infoPlistPath)),
        let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
        let info = plist as? [String: Any]
      else { continue }
      return AppBundleDetails(
        bundleID: text(info["CFBundleIdentifier"]),
        name: text(info["CFBundleDisplayName"]) ?? text(info["CFBundleName"])
          ?? fileName(ofAppAt: path))
    }
    return nil
  }

  /// The file name without `.app`.
  static func fileName(ofAppAt path: String) -> String {
    ((path as NSString).lastPathComponent as NSString).deletingPathExtension
  }

  /// Some apps start their name with an invisible character: WhatsApp uses U+200E. It would break
  /// sorting by name. `controlCharacters` includes these format characters.
  private static func text(_ value: Any?) -> String? {
    guard let value = value as? String else { return nil }
    let trimmed = value.trimmingCharacters(
      in: .whitespacesAndNewlines.union(.controlCharacters))
    return trimmed.isEmpty ? nil : trimmed
  }
}
