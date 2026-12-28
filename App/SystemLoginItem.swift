import ServiceManagement
import TrackerCore
import TrackerUI
import os

/// Start at login, managed by macOS.
final class SystemLoginItem: LoginItemManaging {
  private let service = SMAppService.mainApp
  private let setup = LoginItemSetup()
  private let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "LoginItem")

  var status: LoginItemStatus {
    switch service.status {
    case .enabled: .enabled
    case .requiresApproval: .requiresApproval
    // macOS can also report `notFound` for an app that was never registered.
    case .notRegistered, .notFound: .disabled
    @unknown default: .unavailable
    }
  }

  func setEnabled(_ enabled: Bool) throws {
    do {
      if enabled {
        try service.register()
      } else if status != .disabled {
        try service.unregister()
      }
    } catch {
      let rawStatus = service.status.rawValue
      logger.error("Changing to \(enabled) failed with status \(rawStatus): \(error)")
      // Registering also fails when it is done already or only waits for the user's approval.
      guard enabled, status == .enabled || status == .requiresApproval else { throw error }
    }
    setup.markDone()
    logger.notice("Changed to \(enabled). Status: \(self.service.status.rawValue)")
  }

  func openSystemSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }
}
