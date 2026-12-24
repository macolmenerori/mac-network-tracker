import SwiftUI

/// Shows the current page. T07 adds the theme and the rest of the navigation.
public struct RootView: View {
  private let dependencies: AppDependencies

  public init(dependencies: AppDependencies) {
    self.dependencies = dependencies
  }

  public var body: some View {
    switch dependencies.navigation.page {
    case .main:
      MainPageView(dependencies: dependencies)
    case .settings:
      SettingsPageView(dependencies: dependencies)
    }
  }
}

#if DEBUG
  #Preview {
    RootView(dependencies: .preview())
  }
#endif
