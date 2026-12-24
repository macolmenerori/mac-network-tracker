#if DEBUG
  import Foundation
  import TrackerCore

  extension AppDependencies {
    /// Dependencies for SwiftUI previews. `TrackerTestSupport` cannot be used here, because
    /// this module would then link the fakes into the app.
    static func preview(
      snapshot: TodaySnapshot = .sample,
      loginStatus: LoginItemStatus = .enabled
    ) -> AppDependencies {
      AppDependencies(
        tracker: PreviewTracker(snapshot: snapshot),
        exporter: PreviewExporter(),
        loginItem: PreviewLoginItem(status: loginStatus),
        // A separate suite keeps previews away from the real settings.
        settings: AppSettings(
          defaults: UserDefaults(suiteName: "NetworkTrackerPreviews") ?? .standard),
        navigation: AppNavigation())
    }
  }

  private struct PreviewTracker: UsageTracking {
    let snapshot: TodaySnapshot

    func start() async {}
    func stop() async {}
    func save() async throws {}

    func snapshots() async -> AsyncStream<TodaySnapshot> {
      // Not finished on purpose: the real stream stays open too.
      AsyncStream { $0.yield(snapshot) }
    }
  }

  private struct PreviewExporter: UsageExporting {
    func export(_ format: ExportFormat, to url: URL) async throws {}
  }

  private final class PreviewLoginItem: LoginItemManaging {
    private(set) var status: LoginItemStatus

    init(status: LoginItemStatus) {
      self.status = status
    }

    func setEnabled(_ enabled: Bool) throws {
      status = enabled ? .enabled : .disabled
    }

    func openSystemSettings() {}
  }
#endif
