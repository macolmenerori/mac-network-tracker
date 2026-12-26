import Darwin
import Foundation
import Synchronization
import Testing
import TrackerCore

@testable import TrackerCollector

struct ProcessIdentityResolverTests {
  private static let webKitPath =
    "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/"
    + "com.apple.WebKit.Networking.xpc/Contents/MacOS/com.apple.WebKit.Networking"

  private let apps: TemporaryApps

  init() throws { apps = try TemporaryApps() }

  private func identity(
    path: String?, nettopName: String = "nettop name"
  ) async -> ProcessIdentity {
    await ProcessIdentityResolver(executablePath: { _ in path }, responsiblePID: { _ in nil })
      .identity(pid: 1, nettopName: nettopName)
  }

  private func webKitIdentity(ownerPath: String?) async -> ProcessIdentity {
    await ProcessIdentityResolver(
      executablePath: { $0 == 1 ? Self.webKitPath : ownerPath }, responsiblePID: { _ in 2 }
    ).identity(pid: 1, nettopName: "com.apple.WebKi")
  }

  // MARK: Apps

  @Test func nestedHelpersBelongToTheOutermostAppInEveryVersion() async throws {
    let brave = try apps.add(
      "Brave Browser.app",
      info: ["CFBundleIdentifier": "com.brave.Browser", "CFBundleDisplayName": "Brave Browser"])
    var keys: Set<String> = []
    for version in ["159.1.101.68", "160.1.102.3"] {
      let helper =
        "Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions/"
        + "\(version)/Helpers/Brave Browser Helper.app"
      try apps.add(helper, info: ["CFBundleIdentifier": "com.brave.Browser.helper"])
      let path = apps.path("\(helper)/Contents/MacOS/Brave Browser Helper")
      let identity = await identity(path: path, nettopName: "Brave Browser H")

      #expect(
        identity.app
          == AppIdentity(bundleID: "com.brave.Browser", name: "Brave Browser", path: brave))
      #expect(identity.processName == "Brave Browser Helper")
      #expect(identity.executablePath == path)
      #expect(identity.groupKey == "app:com.brave.Browser")
      keys.insert(identity.key)
    }
    #expect(keys == ["app:com.brave.Browser|Brave Browser Helper"])
  }

  @Test(arguments: [[:], ["CFBundleIdentifier": " "]])
  func anAppWithoutABundleIDUsesItsPath(info: [String: String]) async throws {
    let app = try apps.add("Tool.app", info: info)
    let identity = await identity(path: "\(app)/Contents/MacOS/tool")
    #expect(identity.key == "app:\(app)|tool")
    #expect(identity.groupKey == "app:\(app)")
    #expect(identity.app == AppIdentity(bundleID: nil, name: "Tool", path: app))
  }

  @Test(arguments: [
    (["CFBundleDisplayName": "Display", "CFBundleName": "Bundle"], "Display"),
    (["CFBundleDisplayName": "", "CFBundleName": "Bundle"], "Bundle"),
    (["CFBundleName": "Bundle"], "Bundle"),
    ([:], "File"),
    (["CFBundleDisplayName": "\u{200E}WhatsApp"], "WhatsApp"),
  ])
  func appNamesFollowTheOrder(info: [String: String], name: String) async throws {
    let app = try apps.add("File.app", info: info)
    #expect(await identity(path: "\(app)/Contents/MacOS/file").app?.name == name)
  }

  @Test func aWrappedPhoneAppUsesTheInnerDetailsAndTheOuterPath() async throws {
    try apps.add(
      "Outer.app/Wrapper/Inner.app", infoPlist: "Info.plist",
      info: ["CFBundleIdentifier": "com.example.phone", "CFBundleDisplayName": "Phone App"])
    try FileManager.default.createSymbolicLink(
      atPath: apps.path("Outer.app/WrappedBundle"), withDestinationPath: "Wrapper/Inner.app")

    let identity = await identity(path: apps.path("Outer.app/Wrapper/Inner.app/Inner"))
    #expect(identity.key == "app:com.example.phone|Inner")
    #expect(
      identity.app
        == AppIdentity(
          bundleID: "com.example.phone", name: "Phone App", path: apps.path("Outer.app")))
  }

  @Test func aPhoneBundleWithoutItsWrapperIsAnApp() async throws {
    try apps.add(
      "Inner.app", infoPlist: "Info.plist", info: ["CFBundleIdentifier": "com.example.phone"])
    #expect(await identity(path: apps.path("Inner.app/Inner")).key == "app:com.example.phone|Inner")
  }

  @Test func aDeletedAppIsStillAnApp() async {
    let identity = await identity(path: "/No Such Folder/Gone.app/Contents/MacOS/Gone")
    #expect(identity.key == "app:/No Such Folder/Gone.app|Gone")
    #expect(identity.app?.name == "Gone")
  }

  @Test func foldersThatOnlyLookLikeAppsAreNotApps() async throws {
    for path in [
      "/opt/my.app.backup/tool", "/opt/my.app.backup/Contents/tool", "/opt/plain.app/tool",
      "/opt/.app/Contents/tool", "/opt/tool.app",
    ] {
      let identity = await identity(path: path)
      #expect(identity.key == "path:\(path)")
      #expect(identity.app == nil)
    }
  }

  @Test func anAppInsideAPlainFolderNamedLikeAnAppIsFound() async throws {
    let app = try apps.add("plain.app/Real.app", info: ["CFBundleIdentifier": "com.example.real"])
    #expect(await identity(path: "\(app)/Contents/MacOS/Real").key == "app:com.example.real|Real")
  }

  // MARK: Other executables

  @Test func aDaemonGetsItsFullFileName() async {
    let path = "/System/Library/PrivateFrameworks/AMPDevices.framework/AMPDeviceDiscoveryAgent"
    let identity = await identity(path: path, nettopName: "AMPDeviceDiscov")
    #expect(identity.key == "path:\(path)")
    #expect(identity.processName == "AMPDeviceDiscoveryAgent")
    #expect(identity.groupKey == identity.key)
    #expect(identity.groupName == "AMPDeviceDiscoveryAgent")
  }

  @Test func aVersionNumberIsNotUsedAsAName() async {
    let path = "/Users/someone/.local/share/claude/versions/2.1.358"
    let identity = await identity(path: path, nettopName: "claude")
    #expect(identity.key == "path:\(path)")
    #expect(identity.processName == "claude")
  }

  @Test func aFailedLookupUsesTheNettopName() async {
    #expect(
      await identity(path: nil, nettopName: "curl")
        == ProcessIdentity(key: "name:curl", processName: "curl", executablePath: nil, app: nil))
  }

  // MARK: WebKit

  @Test func webKitTrafficBelongsToTheAppItWorksFor() async throws {
    let safari = try apps.add(
      "Safari.app", info: ["CFBundleIdentifier": "com.apple.Safari", "CFBundleName": "Safari"])
    let identity = await webKitIdentity(ownerPath: "\(safari)/Contents/MacOS/Safari")
    #expect(identity.key == "app:com.apple.Safari|com.apple.WebKit.Networking")
    #expect(identity.groupKey == "app:com.apple.Safari")
    #expect(identity.groupName == "Safari")
    #expect(identity.processName == "com.apple.WebKit.Networking")
    #expect(identity.executablePath == Self.webKitPath)
  }

  @Test(arguments: ["/usr/libexec/textunderstandingd", nil])
  func webKitWithoutAnOwningAppIsAnOrdinaryExecutable(ownerPath: String?) async {
    let identity = await webKitIdentity(ownerPath: ownerPath)
    #expect(identity.key == "path:\(Self.webKitPath)")
    #expect(identity.app == nil)
  }

  @Test func webKitWithAnUnknownOwnerIsAnOrdinaryExecutable() async {
    #expect(await identity(path: Self.webKitPath).key == "path:\(Self.webKitPath)")
  }

  /// Otherwise a tool started in a terminal would count as the terminal.
  @Test func onlyWebKitProcessesAskForTheirOwner() async {
    let asked = Mutex(false)
    for path in ["/usr/bin/curl", "/opt/com.apple.WebKit.Networking"] {
      let resolver = ProcessIdentityResolver(
        executablePath: { _ in path },
        responsiblePID: { _ in
          asked.withLock { $0 = true }
          return nil
        })
      _ = await resolver.identity(pid: 1, nettopName: "curl")
    }
    #expect(asked.withLock { $0 } == false)
  }

  // MARK: Caching

  @Test func detailsAreReadOnceButRetriedAfterAFailure() async throws {
    let app = apps.path("Late.app")
    let resolver = ProcessIdentityResolver(
      executablePath: { _ in "\(app)/Contents/MacOS/Late" }, responsiblePID: { _ in nil })
    #expect(await resolver.identity(pid: 1, nettopName: "Late").key == "app:\(app)|Late")

    try apps.add("Late.app", info: ["CFBundleIdentifier": "com.example.late"])
    #expect(await resolver.identity(pid: 1, nettopName: "Late").key == "app:com.example.late|Late")

    try FileManager.default.removeItem(atPath: app)
    #expect(await resolver.identity(pid: 1, nettopName: "Late").key == "app:com.example.late|Late")
  }

  @Test func aReusedPIDGetsTheNewIdentity() async {
    let path = Mutex("/usr/bin/curl")
    let resolver = ProcessIdentityResolver(
      executablePath: { _ in path.withLock { $0 } }, responsiblePID: { _ in nil })
    #expect(await resolver.identity(pid: 1, nettopName: "curl").key == "path:/usr/bin/curl")
    path.withLock { $0 = "/usr/bin/ssh" }
    #expect(await resolver.identity(pid: 1, nettopName: "ssh").key == "path:/usr/bin/ssh")
  }

  // MARK: Real processes

  @Test func findsItsOwnPathAndThatOfARootProcess() {
    #expect(ProcessLookup.executablePath(of: getpid())?.hasPrefix("/") == true)
    #expect(ProcessLookup.executablePath(of: 1) == "/sbin/launchd")
    #expect(ProcessLookup.executablePath(of: -1) == nil)
  }

  @Test func ownerLookupNeverReturnsTheProcessItself() {
    #expect(ProcessLookup.owner(of: getpid()) != getpid())
    #expect(ProcessLookup.owner(of: -1) == nil)
  }
}
