import AppKit
import SwiftUI
import Testing
import TrackerCore

@testable import TrackerUI

@MainActor
struct WindowAppearanceTests {
  @Test func everyThemeHasItsAppearance() {
    #expect(AppTheme.automatic.appearance == nil)
    #expect(AppTheme.light.appearance?.name == .aqua)
    #expect(AppTheme.dark.appearance?.name == .darkAqua)
  }

  @Test func theWindowFollowsTheTheme() {
    let window = NSWindow()
    window.isReleasedWhenClosed = false
    let view = WindowAppearanceView()
    view.theme = .dark
    window.contentView?.addSubview(view)
    #expect(window.appearance?.name == .darkAqua)

    view.theme = .light
    #expect(window.appearance?.name == .aqua)
    view.theme = .automatic
    #expect(window.appearance == nil)
  }

  @Test func theRootViewAppliesAThemeChange() async throws {
    let temporary = try TemporaryDefaults()
    let preview = AppDependencies.preview()
    let settings = AppSettings(defaults: temporary.defaults)
    settings.theme = .dark
    let dependencies = AppDependencies(
      tracker: preview.tracker, exporter: preview.exporter, loginItem: preview.loginItem,
      settings: settings, navigation: preview.navigation)

    let window = NSWindow()
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: RootView(dependencies: dependencies))
    window.layoutIfNeeded()
    #expect(window.appearance?.name == .darkAqua)

    settings.theme = .automatic
    for _ in 0..<100 where window.appearance != nil {
      try await Task.sleep(for: .milliseconds(10))
      window.layoutIfNeeded()
    }
    #expect(window.appearance == nil)
  }
}
