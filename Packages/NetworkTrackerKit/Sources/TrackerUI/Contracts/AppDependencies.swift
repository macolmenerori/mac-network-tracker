import TrackerCore

/// Everything the pages need. Created in `App/Composition`.
@MainActor
public struct AppDependencies {
  public let tracker: any UsageTracking
  public let exporter: any UsageExporting
  public let loginItem: any LoginItemManaging
  public let settings: AppSettings
  public let navigation: AppNavigation

  public init(
    tracker: any UsageTracking, exporter: any UsageExporting,
    loginItem: any LoginItemManaging, settings: AppSettings, navigation: AppNavigation
  ) {
    self.tracker = tracker
    self.exporter = exporter
    self.loginItem = loginItem
    self.settings = settings
    self.navigation = navigation
  }
}
