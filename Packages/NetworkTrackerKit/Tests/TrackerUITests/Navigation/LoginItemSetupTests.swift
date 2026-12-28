import Foundation
import Testing
import TrackerCore
import TrackerTestSupport
import TrackerUI

@MainActor
struct LoginItemSetupTests {
  private static let installedURL = URL(filePath: "/Applications/NetworkTracker.app")

  private let temporary: TemporaryDefaults
  private let setup: LoginItemSetup

  init() throws {
    temporary = try TemporaryDefaults()
    setup = LoginItemSetup(defaults: temporary.defaults)
  }

  @Test func theFirstLaunchTurnsItOnOnce() throws {
    let loginItem = FakeLoginItem()
    try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    #expect(loginItem.status == .enabled)
    #expect(loginItem.requestedValues == [true])
  }

  @Test(arguments: [
    "/Users/someone/Applications/NetworkTracker.app",
    "/Users/someone/Downloads/NetworkTracker.app",
    "/ApplicationsOld/NetworkTracker.app",
    "/Applications/../tmp/NetworkTracker.app",
  ])
  func otherLocationsNeverTurnItOn(path: String) throws {
    let loginItem = FakeLoginItem()
    try setup.runIfNeeded(loginItem, appURL: URL(filePath: path))
    #expect(loginItem.requestedValues.isEmpty)
    // Moving the app to /Applications later still turns it on.
    #expect(!setup.isDone)
  }

  @Test func aSubfolderOfApplicationsCounts() throws {
    let loginItem = FakeLoginItem()
    try setup.runIfNeeded(
      loginItem, appURL: URL(filePath: "/Applications/Utilities/NetworkTracker.app"))
    #expect(loginItem.status == .enabled)
  }

  @Test(arguments: [LoginItemStatus.enabled, .requiresApproval])
  func anExistingRegistrationIsLeftAlone(status: LoginItemStatus) throws {
    let loginItem = FakeLoginItem(status: status)
    try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    #expect(loginItem.requestedValues.isEmpty)
    #expect(setup.isDone)
  }

  @Test func aFailureIsTriedAgainAtTheNextLaunch() throws {
    let loginItem = FakeLoginItem()
    loginItem.changeError = CocoaError(.featureUnsupported)
    #expect(throws: CocoaError.self) {
      try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    }
    #expect(!setup.isDone)

    loginItem.changeError = nil
    try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    #expect(loginItem.status == .enabled)
    #expect(setup.isDone)
  }

  @Test func turningItOffIsRespected() throws {
    let loginItem = FakeLoginItem()
    try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    try loginItem.setEnabled(false)
    try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    #expect(loginItem.status == .disabled)
  }

  @Test func aChoiceMadeBeforeTheSetupSucceedsIsRespected() throws {
    let loginItem = FakeLoginItem()
    setup.markDone()
    try setup.runIfNeeded(loginItem, appURL: Self.installedURL)
    #expect(loginItem.requestedValues.isEmpty)
  }
}
