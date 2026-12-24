public enum LoginItemStatus: Sendable, Hashable {
  case enabled
  case disabled
  /// Registered, but the user must allow it in System Settings.
  case requiresApproval
  case unavailable
}

@MainActor
public protocol LoginItemManaging: AnyObject {
  /// Always read from the system, never from saved preferences.
  var status: LoginItemStatus { get }
  func setEnabled(_ enabled: Bool) throws
  func openSystemSettings()
}
