import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerUI

@MainActor
struct SettingsPageModelTests {
  private struct ChangeError: LocalizedError {
    var errorDescription: String? { "Not permitted." }
  }

  @Test(arguments: [
    (LoginItemStatus.enabled, true, true),
    (.disabled, false, true),
    (.requiresApproval, true, true),
    (.unavailable, false, false),
  ])
  func switchFollowsTheStatus(status: LoginItemStatus, isOn: Bool, canChange: Bool) {
    let model = SettingsPageModel(loginItem: FakeLoginItem(status: status))
    #expect(model.loginStatus == status)
    #expect(model.startsAtLogin == isOn)
    #expect(model.canChangeStartAtLogin == canChange)
    #expect(model.loginError == nil)
  }

  @Test func refreshingShowsChangesMadeInSystemSettings() {
    let loginItem = FakeLoginItem(status: .requiresApproval)
    let model = SettingsPageModel(loginItem: loginItem)
    loginItem.status = .enabled
    model.refreshLoginStatus()
    #expect(model.loginStatus == .enabled)
  }

  @Test(arguments: [true, false])
  func changingTheSwitchChangesTheLoginItem(isOn: Bool) {
    let loginItem = FakeLoginItem(status: isOn ? .disabled : .enabled)
    let model = SettingsPageModel(loginItem: loginItem)
    model.setStartsAtLogin(isOn)
    #expect(loginItem.requestedValues == [isOn])
    #expect(model.startsAtLogin == isOn)
    #expect(model.loginError == nil)
  }

  @Test func aFailedChangeShowsTheErrorAndTheRealStatus() throws {
    let loginItem = FakeLoginItem(status: .disabled)
    loginItem.changeError = ChangeError()
    let model = SettingsPageModel(loginItem: loginItem)
    model.setStartsAtLogin(true)
    #expect(!model.startsAtLogin)
    #expect(try #require(model.loginError).contains("Not permitted."))
  }

  @Test func theStatusIsReadAgainAfterAFailedChange() {
    let loginItem = FakeLoginItem(status: .disabled)
    let model = SettingsPageModel(loginItem: loginItem)
    loginItem.changeError = ChangeError()
    loginItem.status = .requiresApproval
    model.setStartsAtLogin(true)
    #expect(model.loginStatus == .requiresApproval)
  }

  @Test func aSuccessfulChangeRemovesTheError() {
    let loginItem = FakeLoginItem(status: .disabled)
    loginItem.changeError = ChangeError()
    let model = SettingsPageModel(loginItem: loginItem)
    model.setStartsAtLogin(true)
    loginItem.changeError = nil
    model.setStartsAtLogin(true)
    #expect(model.loginError == nil)
    #expect(model.startsAtLogin)
  }

  @Test func refreshingKeepsTheErrorUntilTheStatusChanges() {
    let loginItem = FakeLoginItem(status: .disabled)
    loginItem.changeError = ChangeError()
    let model = SettingsPageModel(loginItem: loginItem)
    model.setStartsAtLogin(true)
    model.refreshLoginStatus()
    #expect(model.loginError != nil)
    loginItem.status = .enabled
    model.refreshLoginStatus()
    #expect(model.loginError == nil)
  }

  @Test func opensSystemSettings() {
    let loginItem = FakeLoginItem(status: .requiresApproval)
    SettingsPageModel(loginItem: loginItem).openSystemSettings()
    #expect(loginItem.openSystemSettingsCount == 1)
  }

  @Test func labels() {
    #expect(AmountUnit.allCases.map(\.label) == ["Automatic", "MB", "GB", "TB"])
    #expect(SpeedUnit.allCases.map(\.label) == ["MB/s", "Mbps"])
    #expect(AppTheme.allCases.map(\.label) == ["Automatic", "Light", "Dark"])
  }
}
