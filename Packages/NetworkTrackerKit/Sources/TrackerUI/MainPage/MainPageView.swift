import SwiftUI
import TrackerCore

/// Today's usage: the total, the current speed and the list of apps.
public struct MainPageView: View {
  @State private var model: MainPageModel
  @State private var icons = AppIconProvider()
  private let settings: AppSettings
  private let navigation: AppNavigation

  public init(dependencies: AppDependencies) {
    settings = dependencies.settings
    navigation = dependencies.navigation
    _model = State(
      initialValue: MainPageModel(
        tracker: dependencies.tracker, settings: dependencies.settings))
  }

  public var body: some View {
    VStack(spacing: 0) {
      MainPageHeader(model: model, settings: settings) { navigation.page = .settings }
      Divider()
      if let message = model.interruption {
        InterruptionBanner(message: message)
        Divider()
      }
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    // Ends together with the page, and with it the subscription.
    .task { await model.run() }
  }

  @ViewBuilder private var content: some View {
    switch model.content {
    case .blank, .interruptedWithoutUsage:
      Color.clear
    case .starting:
      ProgressView("Starting…")
    case .noUsage:
      ContentUnavailableView(
        "No network usage yet today", systemImage: "network",
        description: Text("Apps appear here as soon as they use the network."))
    case .list:
      UsageList(model: model, settings: settings, icons: icons)
    }
  }
}

private struct InterruptionBanner: View {
  let message: String

  var body: some View {
    Label {
      Text(message)
    } icon: {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(.yellow)
    }
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .accessibilityElement(children: .combine)
  }
}

#if DEBUG
  extension TodaySnapshot {
    fileprivate func with(_ status: TrackingStatus) -> TodaySnapshot {
      var copy = self
      copy.status = status
      return copy
    }
  }

  @MainActor private func page(_ snapshot: TodaySnapshot, _ scheme: ColorScheme) -> some View {
    MainPageView(dependencies: .preview(snapshot: snapshot))
      .frame(width: 420, height: 600)
      .preferredColorScheme(scheme)
  }

  #Preview("Usage, light") { page(.sample, .light) }
  #Preview("Usage, dark") { page(.sample, .dark) }
  #Preview("Empty, light") { page(.sampleEmpty, .light) }
  #Preview("Empty, dark") { page(.sampleEmpty, .dark) }
  #Preview("Starting, light") { page(.sampleEmpty.with(.starting), .light) }
  #Preview("Starting, dark") { page(.sampleEmpty.with(.starting), .dark) }
  #Preview("Starting with usage, light") { page(.sample.with(.starting), .light) }
  #Preview("Starting with usage, dark") { page(.sample.with(.starting), .dark) }
  #Preview("Interrupted, light") { page(.sampleInterrupted, .light) }
  #Preview("Interrupted, dark") { page(.sampleInterrupted, .dark) }
  #Preview("Interrupted, empty, light") {
    page(.sampleEmpty.with(.interrupted(message: "Network data is unavailable.")), .light)
  }
  #Preview("Interrupted, empty, dark") {
    page(.sampleEmpty.with(.interrupted(message: "Network data is unavailable.")), .dark)
  }
#endif
