import Foundation
import TrackerCore

/// Stub: never registers anything. T07 implements it.
final class SystemLoginItem: LoginItemManaging {
  var status: LoginItemStatus { .unavailable }

  func setEnabled(_ enabled: Bool) throws {
    throw CocoaError(.featureUnsupported)
  }

  func openSystemSettings() {}
}
