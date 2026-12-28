import AppKit
import SwiftUI
import TrackerCore

/// Applies the theme to the window that contains it.
///
/// `preferredColorScheme(nil)` is not used, because on macOS it can leave parts of the window in
/// the previous theme.
struct WindowAppearance: NSViewRepresentable {
  let theme: AppTheme

  func makeNSView(context: Context) -> WindowAppearanceView { WindowAppearanceView() }

  func updateNSView(_ view: WindowAppearanceView, context: Context) {
    view.theme = theme
  }
}

final class WindowAppearanceView: NSView {
  var theme = AppTheme.automatic {
    didSet { apply() }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    apply()
  }

  private func apply() {
    window?.appearance = theme.appearance
  }
}

extension AppTheme {
  /// Nil follows the system.
  var appearance: NSAppearance? {
    switch self {
    case .automatic: nil
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }
}
