import AppKit
import SwiftUI
import TrackerCore

/// One app, or one process of an expanded app.
struct UsageRow: View {
  let model: MainPageModel
  let name: String
  let bytes: ByteCount
  /// Nil when the live speed is switched off.
  let speed: ByteRate?
  /// Nil for the processes of an app.
  var icon: NSImage?

  var body: some View {
    HStack(spacing: 8) {
      if let icon {
        Image(nsImage: icon)
          .resizable()
          .frame(width: 28, height: 28)
      }
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 8) {
          Text(name)
            .truncationMode(.middle)
            .help(name)
          Spacer(minLength: 0)
          Text(model.amount(bytes.total))
            .fixedSize()
        }
        HStack(spacing: 8) {
          Text("↓ \(model.amount(bytes.received))")
          Text("↑ \(model.amount(bytes.sent))")
          Spacer(minLength: 0)
          if let speed { SpeedText(speed: model.speed(speed.total)) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      .lineLimit(1)
      .monospacedDigit()
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .ignore)
    // Without a role, macOS leaves out the value, and VoiceOver would read only the name.
    .accessibilityAddTraits(.isStaticText)
    .accessibilityLabel(name)
    .accessibilityValue(accessibilityValue)
  }

  private var accessibilityValue: String {
    var parts = [
      "\(model.amount(bytes.total)) today",
      "\(model.amount(bytes.received)) downloaded",
      "\(model.amount(bytes.sent)) uploaded",
    ]
    if let speed {
      parts.append(
        model.speed(speed.total).text.map { "current speed \($0)" } ?? "speed unavailable")
    }
    return parts.joined(separator: ", ")
  }
}

struct SpeedText: View {
  let speed: MainPageModel.Speed

  var body: some View {
    Text(speed.text ?? "–")
      .foregroundStyle(speed.isIdle ? .tertiary : .primary)
  }
}
