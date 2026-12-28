import SwiftUI

/// Shows the current page and applies the theme to the window.
public struct RootView: View {
  private let dependencies: AppDependencies

  public init(dependencies: AppDependencies) {
    self.dependencies = dependencies
  }

  public var body: some View {
    page
      .background(WindowAppearance(theme: dependencies.settings.theme))
  }

  @ViewBuilder private var page: some View {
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
