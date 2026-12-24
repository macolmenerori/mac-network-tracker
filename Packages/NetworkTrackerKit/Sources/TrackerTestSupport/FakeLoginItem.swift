import TrackerCore

/// Changes nothing on the Mac.
@MainActor
public final class FakeLoginItem: LoginItemManaging {
  /// Set it to simulate a change made in System Settings.
  public var status: LoginItemStatus
  /// When set, every `setEnabled(_:)` fails with it and the status stays as it was.
  public var changeError: (any Error)?
  /// Every requested value, failures included.
  public private(set) var requestedValues: [Bool] = []
  public private(set) var openSystemSettingsCount = 0

  public init(status: LoginItemStatus = .disabled) {
    self.status = status
  }

  public func setEnabled(_ enabled: Bool) throws {
    requestedValues.append(enabled)
    if let changeError { throw changeError }
    status = enabled ? .enabled : .disabled
  }

  public func openSystemSettings() {
    openSystemSettingsCount += 1
  }
}
