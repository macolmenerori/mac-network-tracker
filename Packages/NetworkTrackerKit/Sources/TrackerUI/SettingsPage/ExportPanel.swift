import AppKit
import TrackerCore
import UniformTypeIdentifiers

/// Asks where to save the export, and in which format.
@MainActor
enum ExportPanel {
  static func chooseDestination() async -> ExportSession.Destination? {
    let panel = NSSavePanel()
    let typeNames = TypeNames()
    panel.title = "Export"
    panel.prompt = "Export"
    panel.allowedContentTypes = ExportFormat.allCases.map(\.contentType)
    panel.currentContentType = ExportFormat.csv.contentType
    panel.showsContentTypes = true
    panel.isExtensionHidden = false
    panel.nameFieldStringValue = suggestedName(for: .csv, on: Date(), in: .current)
    panel.delegate = typeNames

    let response =
      if let window = NSApp.keyWindow ?? NSApp.mainWindow {
        await panel.beginSheetModal(for: window)
      } else {
        await panel.begin()
      }
    // The panel does not keep its delegate alive.
    withExtendedLifetime(typeNames) {}

    guard response == .OK, let url = panel.url else { return nil }
    return ExportSession.Destination(
      format: format(for: url, selected: panel.currentContentType), url: url)
  }

  /// The file name wins, because the user can type another extension than the selected one.
  static func format(for url: URL, selected: UTType?) -> ExportFormat {
    ExportFormat(rawValue: url.pathExtension.lowercased())
      ?? ExportFormat.allCases.first { $0.contentType == selected } ?? .csv
  }

  /// For example `network-usage-2026-12-23.csv`, with the local date.
  static func suggestedName(for format: ExportFormat, on date: Date, in calendar: Calendar)
    -> String
  {
    // Always Gregorian, whichever calendar the Mac uses, so that the names sort by date.
    let day = date.formatted(
      Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
    return "network-usage-\(day).\(format.rawValue)"
  }

  private final class TypeNames: NSObject, NSOpenSavePanelDelegate {
    /// The system's names are long and follow the Mac's language, unlike the rest of the app.
    func panel(_ sender: Any, displayNameFor type: UTType) -> String? {
      ExportFormat.allCases.first { $0.contentType == type }?.rawValue.uppercased()
    }
  }
}

extension ExportFormat {
  var contentType: UTType {
    switch self {
    case .csv: .commaSeparatedText
    case .json: .json
    }
  }
}
