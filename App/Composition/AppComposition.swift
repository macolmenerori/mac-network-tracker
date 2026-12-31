import Foundation
import TrackerCollector
import TrackerCore
import TrackerStorage
import TrackerUI

/// The only place that creates concrete modules.
@MainActor
enum AppComposition {
  /// Changing it would hide the history that users already have.
  nonisolated static let databaseURL = URL.applicationSupportDirectory
    .appending(path: "io.github.macolmenerori.NetworkTracker/usage.sqlite")

  /// Fails only if the database cannot be opened. It can then be called again.
  static func makeDependencies() async throws -> AppDependencies {
    let database = try await openDatabase()
    return AppDependencies(
      tracker: TrackingEngine(
        collector: NettopCollector(),
        identifier: ProcessIdentityResolver(),
        store: database,
        calendar: { .autoupdatingCurrent },
        now: { Date() }),
      exporter: UsageExporter(store: database),
      loginItem: SystemLoginItem(),
      settings: AppSettings(),
      navigation: AppNavigation())
  }

  /// Opening can take seconds when another program has locked the file.
  @concurrent private nonisolated static func openDatabase() async throws -> UsageDatabase {
    try UsageDatabase(url: databaseURL)
  }
}
