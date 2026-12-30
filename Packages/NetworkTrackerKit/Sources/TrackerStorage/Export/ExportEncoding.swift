import Foundation
import TrackerCore

/// Turns records into the text of an export file: the header, every record, then the footer.
protocol ExportEncoder {
  var header: String { get }
  mutating func encode(_ record: HourlyUsage) -> String
  var footer: String { get }
}

extension ExportFormat {
  func makeEncoder(exportedAt: Date, timeZone: TimeZone) -> any ExportEncoder {
    let dates = DateText(timeZone: timeZone)
    return switch self {
    case .csv: CSVExportEncoder(dates: dates)
    case .json: JSONExportEncoder(exportedAt: exportedAt, dates: dates)
    }
  }
}

/// Follows RFC 4180.
struct CSVExportEncoder: ExportEncoder {
  /// Starts with a byte order mark. Without it, Excel does not recognise UTF-8.
  let header =
    "\u{FEFF}hour_start,app_name,app_bundle_id,process_name,executable_path,bytes_in,bytes_out\r\n"
  let footer = ""
  private var dates: DateText

  init(dates: DateText) {
    self.dates = dates
  }

  mutating func encode(_ record: HourlyUsage) -> String {
    let process = record.process
    let fields = [
      dates.text(for: record.hourStart),
      Self.field(process.app?.name),
      Self.field(process.app?.bundleID),
      Self.field(process.processName),
      Self.field(process.executablePath),
      String(record.bytes.received),
      String(record.bytes.sent),
    ]
    return fields.joined(separator: ",") + "\r\n"
  }

  // These work on Unicode scalars, because Swift treats "\r\n", or "=" with a combining mark,
  // as one character that is equal to neither part.

  private static func field(_ text: String?) -> String {
    guard let text else { return "" }
    let value = isFormula(text) ? "'" + text : text
    let needsQuotes = value.unicodeScalars.contains {
      $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n"
    }
    guard needsQuotes else { return value }
    var result = "\""
    for scalar in value.unicodeScalars {
      if scalar == "\"" { result += "\"" }
      result.unicodeScalars.append(scalar)
    }
    return result + "\""
  }

  /// Whether a spreadsheet could run the text. Some ignore whitespace before a formula.
  private static func isFormula(_ text: String) -> Bool {
    let first = text.unicodeScalars.first {
      !$0.properties.isWhitespace && $0.properties.generalCategory != .control
    }
    return switch first {
    case "=", "+", "-", "@": true
    default: false
    }
  }
}

/// One record per line. Written by hand because `JSONEncoder` does not keep the order of keys
/// and needs all records at once.
struct JSONExportEncoder: ExportEncoder {
  let header: String
  private var dates: DateText
  private var isEmpty = true

  init(exportedAt: Date, dates: DateText) {
    self.dates = dates
    let date = self.dates.text(for: exportedAt)
    header = "{\"version\":1,\"exported_at\":\"\(date)\",\"records\":["
  }

  var footer: String { isEmpty ? "]}\n" : "\n]}\n" }

  mutating func encode(_ record: HourlyUsage) -> String {
    let process = record.process
    let fields = [
      "\"hour_start\":\"\(dates.text(for: record.hourStart))\"",
      "\"app_name\":\(Self.value(process.app?.name))",
      "\"app_bundle_id\":\(Self.value(process.app?.bundleID))",
      "\"process_name\":\(Self.value(process.processName))",
      "\"executable_path\":\(Self.value(process.executablePath))",
      "\"bytes_in\":\(record.bytes.received)",
      "\"bytes_out\":\(record.bytes.sent)",
    ]
    defer { isEmpty = false }
    return (isEmpty ? "\n{" : ",\n{") + fields.joined(separator: ",") + "}"
  }

  private static func value(_ text: String?) -> String {
    guard let text else { return "null" }
    var result = "\""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "\"": result += "\\\""
      case "\\": result += "\\\\"
      case "\u{0}"..<"\u{20}":
        let code = String(scalar.value, radix: 16)
        result += "\\u" + String(repeating: "0", count: 4 - code.count) + code
      default: result.unicodeScalars.append(scalar)
      }
    }
    return result + "\""
  }
}

/// ISO 8601 with the UTC offset that applies on each date, such as `2026-12-23T17:00:00+01:00`.
struct DateText {
  private let style: Date.ISO8601FormatStyle
  /// Many records in a row share an hour, and formatting a date is slow.
  private var last: (date: Date, text: String)?

  init(timeZone: TimeZone) {
    style = Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone)
  }

  mutating func text(for date: Date) -> String {
    if let last, last.date == date { return last.text }
    let text = date.formatted(style)
    last = (date, text)
    return text
  }
}
