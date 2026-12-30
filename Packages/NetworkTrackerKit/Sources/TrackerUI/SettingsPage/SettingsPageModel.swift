import Observation
import TrackerCore

/// The start at login setting, as the settings page shows it.
@MainActor @Observable
final class SettingsPageModel {
  /// The last status read from the system.
  private(set) var loginStatus: LoginItemStatus
  /// Why the last change failed.
  private(set) var loginError: String?

  @ObservationIgnored private let loginItem: any LoginItemManaging

  init(loginItem: any LoginItemManaging) {
    self.loginItem = loginItem
    loginStatus = loginItem.status
  }

  /// Also on while macOS waits for the user's approval, because the app is registered then, and
  /// turning the switch off must be possible.
  var startsAtLogin: Bool {
    switch loginStatus {
    case .enabled, .requiresApproval: true
    case .disabled, .unavailable: false
    }
  }

  var canChangeStartAtLogin: Bool { loginStatus != .unavailable }

  /// The user can change the status in System Settings at any time.
  func refreshLoginStatus() {
    let status = loginItem.status
    guard status != loginStatus else { return }
    loginStatus = status
    // It described an attempt to leave a status that no longer applies.
    loginError = nil
  }

  func setStartsAtLogin(_ isOn: Bool) {
    // Cleared first, so that the same error twice in a row still updates the page. Otherwise
    // the switch could stay where the user put it.
    loginError = nil
    do {
      try loginItem.setEnabled(isOn)
    } catch {
      loginError = "Could not change this setting. \(error.localizedDescription)"
    }
    loginStatus = loginItem.status
  }

  func openSystemSettings() {
    loginItem.openSystemSettings()
  }
}
