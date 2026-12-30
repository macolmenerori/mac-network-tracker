import AppKit
import SwiftUI
import TrackerCore

/// All settings, on one page.
public struct SettingsPageView: View {
  @State private var model: SettingsPageModel
  @Bindable private var settings: AppSettings
  private let dependencies: AppDependencies
  private let exportSession: ExportSession
  private let version: String?

  public init(dependencies: AppDependencies) {
    self.init(
      dependencies: dependencies, exportSession: .shared,
      version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
  }

  init(dependencies: AppDependencies, exportSession: ExportSession, version: String?) {
    self.dependencies = dependencies
    self.exportSession = exportSession
    self.version = version
    settings = dependencies.settings
    _model = State(initialValue: SettingsPageModel(loginItem: dependencies.loginItem))
  }

  public var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      Form {
        Section("General") {
          LoginSetting(model: model)
          Picker("Theme", selection: $settings.theme) {
            ForEach(AppTheme.allCases, id: \.self) { Text($0.label) }
          }
        }
        Section("Units") {
          Picker("Data", selection: $settings.amountUnit) {
            ForEach(AmountUnit.allCases, id: \.self) { Text($0.label) }
          }
          .accessibilityLabel("Data unit")
          Picker("Speed", selection: $settings.speedUnit) {
            ForEach(SpeedUnit.allCases, id: \.self) { Text($0.label) }
          }
          .accessibilityLabel("Speed unit")
        }
        Section {
          ExportSetting(session: exportSession) {
            exportSession.start(
              tracker: dependencies.tracker, exporter: dependencies.exporter,
              chooseDestination: ExportPanel.chooseDestination)
          }
        } header: {
          Text("History")
        } footer: {
          versionLine
        }
      }
      .formStyle(.grouped)
    }
    .onAppear { model.refreshLoginStatus() }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      model.refreshLoginStatus()
    }
    .onDisappear { exportSession.pageClosed() }
  }

  private var header: some View {
    HStack(spacing: 12) {
      Button("Back", systemImage: "chevron.backward") {
        dependencies.navigation.page = .main
      }
      .labelStyle(.iconOnly)
      .help("Back")
      // Escape.
      .keyboardShortcut(.cancelAction)
      Text("Settings")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      Spacer()
    }
    .padding(16)
  }

  @ViewBuilder private var versionLine: some View {
    if let version {
      Text("Version \(version)")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
  }
}

private struct LoginSetting: View {
  let model: SettingsPageModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Toggle(
        "Start at login",
        isOn: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) })
      )
      .disabled(!model.canChangeStartAtLogin)

      switch model.loginStatus {
      case .enabled, .disabled:
        EmptyView()
      case .requiresApproval:
        Text("macOS needs your approval before Network Tracker can start at login.")
          .settingNote()
        Button("Open System Settings") { model.openSystemSettings() }
      case .unavailable:
        Text("Start at login is not available on this Mac.")
          .settingNote()
      }

      if let error = model.loginError {
        ErrorNote(message: error)
      }
    }
  }
}

private struct ExportSetting: View {
  let session: ExportSession
  let export: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      LabeledContent("Export all metrics") {
        Button("Export…", action: export)
          .disabled(session.isBusy)
          .accessibilityLabel("Export all metrics")
      }

      switch session.state {
      case .idle, .choosing:
        EmptyView()
      case .exporting:
        HStack(spacing: 6) {
          ProgressView()
            .controlSize(.small)
            .accessibilityHidden(true)
          Text("Exporting…")
            .settingNote()
        }
      case .finished(let url):
        HStack {
          Text("Exported \(url.lastPathComponent)")
            .settingNote()
          Spacer(minLength: 8)
          Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([url])
          }
        }
      case .failed(let message):
        ErrorNote(message: message)
      }
    }
  }
}

private struct ErrorNote: View {
  let message: String

  var body: some View {
    Label(message, systemImage: "exclamationmark.triangle.fill")
      .font(.callout)
      .foregroundStyle(.red)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityElement(children: .combine)
  }
}

extension View {
  /// Explains a setting. Wraps instead of being cut off.
  fileprivate func settingNote() -> some View {
    font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
}

#if DEBUG
  @MainActor private func page(
    _ status: LoginItemStatus, _ scheme: ColorScheme, export: ExportSession.State = .idle
  ) -> some View {
    SettingsPageView(
      dependencies: .preview(loginStatus: status), exportSession: ExportSession(state: export),
      version: "1.0.0"
    )
    .frame(width: 420, height: 600)
    .preferredColorScheme(scheme)
  }

  private let exportedFile = URL(filePath: "/tmp/network-usage-2026-12-23.csv")

  #Preview("Enabled, light") { page(.enabled, .light) }
  #Preview("Enabled, dark") { page(.enabled, .dark) }
  #Preview("Disabled, light") { page(.disabled, .light) }
  #Preview("Disabled, dark") { page(.disabled, .dark) }
  #Preview("Requires approval, light") { page(.requiresApproval, .light) }
  #Preview("Requires approval, dark") { page(.requiresApproval, .dark) }
  #Preview("Unavailable, light") { page(.unavailable, .light) }
  #Preview("Unavailable, dark") { page(.unavailable, .dark) }
  #Preview("Exporting") { page(.enabled, .light, export: .exporting) }
  #Preview("Exported") { page(.enabled, .light, export: .finished(exportedFile)) }
  #Preview("Export failed") {
    page(.enabled, .light, export: .failed(message: "Could not export. The disk is full."))
  }
#endif
