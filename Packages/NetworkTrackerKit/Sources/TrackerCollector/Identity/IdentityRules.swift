import Foundation
import TrackerCore

/// The "Process identity" rules from `AGENTS.md`, without any system calls.
enum IdentityRules {
  /// Returns nil if the app has no readable `Info.plist`.
  typealias DetailsLookup = (_ appPath: String) -> AppBundleDetails?

  /// WebKit does the networking of Safari, Mail and other apps in shared system processes. Their
  /// own path does not say which app they work for.
  static func isWebKitProcess(executablePath: String) -> Bool {
    executablePath.hasPrefix("/System/")
      && fileName(executablePath).hasPrefix("com.apple.WebKit.")
  }

  /// - Parameters:
  ///   - executablePath: nil if the lookup failed.
  ///   - ownerPath: for WebKit processes, the executable of the process they work for.
  static func identity(
    nettopName: String, executablePath: String?, ownerPath: String?, details: DetailsLookup
  ) -> ProcessIdentity {
    guard let executablePath else {
      return ProcessIdentity(
        key: "name:\(nettopName)", processName: nettopName, executablePath: nil, app: nil)
    }

    let executableName = fileName(executablePath)
    let app =
      outermostApp(in: executablePath, details: details)
      ?? ownerPath.flatMap { outermostApp(in: $0, details: details) }
    if let app {
      return ProcessIdentity(
        key: "app:\(app.bundleID ?? app.path)|\(executableName)", processName: executableName,
        executablePath: executablePath, app: app)
    }

    // Some tools install their binary under a version number, which says nothing to the user.
    let processName = executableName.hasPrefix(nettopName) ? executableName : nettopName
    return ProcessIdentity(
      key: "path:\(executablePath)", processName: processName, executablePath: executablePath,
      app: nil)
  }

  private static func outermostApp(in executablePath: String, details: DetailsLookup)
    -> AppIdentity?
  {
    let components = executablePath.split(separator: "/", omittingEmptySubsequences: false)
    // The last component is the executable, which cannot be an app bundle.
    for index in components.indices.dropLast() {
      let component = components[index].lowercased()
      guard component.hasSuffix(".app"), component != ".app" else { continue }

      let path = components[...index].joined(separator: "/")
      if let found = details(path) {
        return AppIdentity(bundleID: found.bundleID, name: found.name, path: path)
      }
      // Without an Info.plist this is a deleted app or a plain folder. The layout tells which.
      if ["Contents", "Wrapper"].contains(components[index + 1]) {
        return AppIdentity(
          bundleID: nil, name: AppBundleReader.fileName(ofAppAt: path), path: path)
      }
    }
    return nil
  }

  private static func fileName(_ path: String) -> String {
    (path as NSString).lastPathComponent
  }
}
