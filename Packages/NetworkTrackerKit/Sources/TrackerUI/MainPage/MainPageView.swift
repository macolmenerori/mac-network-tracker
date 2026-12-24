import SwiftUI

/// Placeholder. T09 implements it.
public struct MainPageView: View {
  private let dependencies: AppDependencies

  public init(dependencies: AppDependencies) {
    self.dependencies = dependencies
  }

  public var body: some View {
    Text("Main page")
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
