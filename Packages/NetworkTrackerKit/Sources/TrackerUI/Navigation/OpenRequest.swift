/// Everything that can open the main window.
public enum OpenRequest: Sendable, Hashable, CaseIterable {
  case launch
  case menuOpenApp
  case openSettings
  case iconClick
  /// The user opened the app again in Finder, Spotlight or Launchpad.
  case reopen
  /// Another copy of the app was started and is about to exit.
  case secondInstance

  /// The page to show, whichever page was visible before.
  public var page: AppPage {
    switch self {
    case .openSettings: .settings
    case .launch, .menuOpenApp, .iconClick, .reopen, .secondInstance: .main
    }
  }
}
