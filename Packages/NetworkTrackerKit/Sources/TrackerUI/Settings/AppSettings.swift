import Foundation
import Observation
import TrackerCore

/// The user's preferences. Each one is saved when it changes.
@MainActor @Observable
public final class AppSettings {
  // The defaults are set in `init` and not here. With a value here, the assignments in `init`
  // would run `didSet`, and launching the app would overwrite saved values it does not know.
  public var amountUnit: AmountUnit {
    didSet { defaults.set(amountUnit.rawValue, forKey: Key.amountUnit) }
  }
  public var speedUnit: SpeedUnit {
    didSet { defaults.set(speedUnit.rawValue, forKey: Key.speedUnit) }
  }
  public var theme: AppTheme {
    didSet { defaults.set(theme.rawValue, forKey: Key.theme) }
  }
  public var showsLiveSpeed: Bool {
    didSet { defaults.set(showsLiveSpeed, forKey: Key.showsLiveSpeed) }
  }

  @ObservationIgnored private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    amountUnit = defaults.value(forKey: Key.amountUnit, default: .automatic)
    speedUnit = defaults.value(forKey: Key.speedUnit, default: .megabytesPerSecond)
    theme = defaults.value(forKey: Key.theme, default: .automatic)
    // Unlike `bool(forKey:)`, this does not turn text such as "yes" into a value.
    showsLiveSpeed = defaults.object(forKey: Key.showsLiveSpeed) as? Bool ?? false
  }

  /// Changing a key loses the setting that users already saved.
  private enum Key {
    static let amountUnit = "amountUnit"
    static let speedUnit = "speedUnit"
    static let theme = "theme"
    static let showsLiveSpeed = "showsLiveSpeed"
  }
}

extension UserDefaults {
  fileprivate func value<Value: RawRepresentable<String>>(
    forKey key: String, default defaultValue: Value
  ) -> Value {
    (object(forKey: key) as? String).flatMap(Value.init(rawValue:)) ?? defaultValue
  }
}
