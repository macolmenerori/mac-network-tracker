import Foundation
import Testing
import TrackerCore
import TrackerUI

@MainActor
struct AppSettingsTests {
  @Test func everyAmountUnitIsSaved() throws {
    try expectSaved(\.amountUnit, values: AmountUnit.allCases)
  }

  @Test func everySpeedUnitIsSaved() throws {
    try expectSaved(\.speedUnit, values: SpeedUnit.allCases)
  }

  @Test func everyThemeIsSaved() throws {
    try expectSaved(\.theme, values: AppTheme.allCases)
  }

  @Test func liveSpeedSwitchIsSaved() throws {
    try expectSaved(\.showsLiveSpeed, values: [true, false])
  }

  @Test func settingsAreSavedSeparately() throws {
    try withDefaults { defaults, suite in
      AppSettings(defaults: defaults).theme = .dark
      #expect(savedKeys(in: suite) == ["theme"])

      let reloaded = AppSettings(defaults: defaults)
      #expect(reloaded.theme == .dark)
      #expect(reloaded.amountUnit == .automatic)
      #expect(reloaded.speedUnit == .megabytesPerSecond)
      #expect(reloaded.showsLiveSpeed == false)
    }
  }

  @Test func loadingWritesNothing() throws {
    try withDefaults { defaults, suite in
      _ = AppSettings(defaults: defaults)
      #expect(savedKeys(in: suite).isEmpty)
    }
  }

  @Test func unknownValuesGiveTheDefaultsAndStaySaved() throws {
    try withDefaults { defaults, _ in
      let keys = ["amountUnit", "speedUnit", "theme", "showsLiveSpeed"]
      for key in keys { defaults.set("unknown", forKey: key) }

      expectDefaults(AppSettings(defaults: defaults))
      for key in keys { #expect(defaults.object(forKey: key) as? String == "unknown") }
    }
  }

  @Test func valuesOfTheWrongTypeGiveTheDefaultsAndStaySaved() throws {
    try withDefaults { defaults, _ in
      let keys = ["amountUnit", "speedUnit", "theme", "showsLiveSpeed"]
      for key in keys { defaults.set(7, forKey: key) }

      expectDefaults(AppSettings(defaults: defaults))
      for key in keys { #expect(defaults.object(forKey: key) as? Int == 7) }
    }
  }

  @Test func changingASettingReplacesAnUnknownValue() throws {
    try withDefaults { defaults, _ in
      defaults.set("unknown", forKey: "amountUnit")
      AppSettings(defaults: defaults).amountUnit = .gigabytes
      #expect(AppSettings(defaults: defaults).amountUnit == .gigabytes)
    }
  }

  // MARK: - Helpers

  private func expectSaved<Value: Equatable>(
    _ setting: ReferenceWritableKeyPath<AppSettings, Value>, values: [Value],
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    try withDefaults { defaults, _ in
      for value in values {
        AppSettings(defaults: defaults)[keyPath: setting] = value
        let reloaded = AppSettings(defaults: defaults)[keyPath: setting]
        #expect(reloaded == value, sourceLocation: sourceLocation)
      }
    }
  }

  private func expectDefaults(
    _ settings: AppSettings, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #expect(settings.amountUnit == .automatic, sourceLocation: sourceLocation)
    #expect(settings.speedUnit == .megabytesPerSecond, sourceLocation: sourceLocation)
    #expect(settings.theme == .automatic, sourceLocation: sourceLocation)
    #expect(settings.showsLiveSpeed == false, sourceLocation: sourceLocation)
  }

  /// Only the keys of this suite: `dictionaryRepresentation()` would include system-wide ones.
  private func savedKeys(in suite: String) -> Set<String> {
    Set((UserDefaults.standard.persistentDomain(forName: suite) ?? [:]).keys)
  }

  /// The suite is a file path, so that it can be deleted. With a plain name, macOS leaves a file
  /// in `~/Library/Preferences` even after `removePersistentDomain(forName:)`.
  private func withDefaults(_ body: (UserDefaults, String) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "AppSettingsTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let suite = folder.appending(path: "settings").path(percentEncoded: false)
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults, suite)
  }
}
