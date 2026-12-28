import TrackerCore
import TrackerTestSupport
import TrackerUI

/// The only place that creates concrete modules. Uses fakes until T12.
@MainActor
enum AppComposition {
  static func makeDependencies() -> AppDependencies {
    let tracker = FakeTracker()
    Task { await SampleTraffic.run(on: tracker) }

    return AppDependencies(
      tracker: tracker,
      exporter: FakeExporter(),
      loginItem: SystemLoginItem(),
      settings: AppSettings(),
      navigation: AppNavigation())
  }
}
