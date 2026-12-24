import SwiftUI

/// Placeholder. T10 implements it.
public struct SettingsPageView: View {
  private let dependencies: AppDependencies

  public init(dependencies: AppDependencies) {
    self.dependencies = dependencies
  }

  public var body: some View {
    Text("Settings")
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
