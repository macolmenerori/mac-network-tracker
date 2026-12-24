import Foundation
import Observation
import TrackerCore

/// Not saved yet: T06 adds persistence with `defaults`.
@MainActor @Observable
public final class AppSettings {
  public var amountUnit: AmountUnit = .automatic
  public var speedUnit: SpeedUnit = .megabytesPerSecond
  public var theme: AppTheme = .automatic
  public var showsLiveSpeed: Bool = false

  @ObservationIgnored private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }
}
