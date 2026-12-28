import SwiftUI
import TrackerCore

/// Today's total and the current speed. Stays in place while the list scrolls.
struct MainPageHeader: View {
  let model: MainPageModel
  @Bindable var settings: AppSettings
  let openSettings: () -> Void

  private var bytes: ByteCount { model.snapshot?.bytes ?? .zero }
  private var speed: ByteRate { model.snapshot?.speed ?? .zero }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top) {
        total
        Spacer(minLength: 8)
        buttons
      }
      HStack(alignment: .top, spacing: 16) {
        amounts
        speeds
      }
      Toggle("Show live speed", isOn: $settings.showsLiveSpeed)
        .toggleStyle(.switch)
        .controlSize(.small)
    }
    .monospacedDigit()
    .lineLimit(1)
    .padding(16)
    // Otherwise the total shrinks when the window is short.
    .fixedSize(horizontal: false, vertical: true)
  }

  private var total: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 6) {
        Text("Today")
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        if model.showsHeaderSpinner {
          ProgressView()
            .controlSize(.mini)
            .accessibilityLabel("Starting")
        }
      }
      Text(model.amount(bytes.total))
        .font(.system(.largeTitle, weight: .semibold))
        .minimumScaleFactor(0.6)
        .accessibilityLabel("Today's total")
        .accessibilityValue(model.amount(bytes.total))
    }
  }

  /// The place for further buttons, such as the planned dashboard.
  private var buttons: some View {
    HStack {
      Button("Settings", systemImage: "gearshape", action: openSettings)
        .labelStyle(.iconOnly)
        .help("Settings")
    }
  }

  private var amounts: some View {
    group("Data") {
      Text("↓ \(model.amount(bytes.received))")
        .accessibilityLabel("Downloaded today")
        .accessibilityValue(model.amount(bytes.received))
      Text("↑ \(model.amount(bytes.sent))")
        .accessibilityLabel("Uploaded today")
        .accessibilityValue(model.amount(bytes.sent))
    }
  }

  private var speeds: some View {
    group("Speed") {
      speedLine("↓", "Download speed", speed.received)
      speedLine("↑", "Upload speed", speed.sent)
    }
  }

  private func speedLine(_ arrow: String, _ label: String, _ value: Double) -> some View {
    let text = model.speed(value).text
    return Text("\(arrow) \(text ?? "–")")
      .accessibilityLabel(label)
      .accessibilityValue(text ?? "speed unavailable")
  }

  private func group(
    _ caption: String, @ViewBuilder lines: () -> some View
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(caption)
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      lines()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // Reads one group after the other, instead of line by line across both.
    .accessibilityElement(children: .contain)
    .accessibilityLabel(caption)
  }
}
