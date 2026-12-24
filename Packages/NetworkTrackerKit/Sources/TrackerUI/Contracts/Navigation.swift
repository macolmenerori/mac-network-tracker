import Observation

public enum AppPage: Sendable, Hashable {
  case main
  case settings
}

@MainActor @Observable
public final class AppNavigation {
  public var page: AppPage = .main
  public init() {}
}
