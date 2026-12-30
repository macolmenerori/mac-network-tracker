import Foundation

let madrid = TimeZone(identifier: "Europe/Madrid")!

/// A strict reader for RFC 4180, written separately from the exporter.
enum CSV {
  struct Malformed: Error {}

  /// The rows without the byte order mark, which must be there.
  static func rows(in text: String) throws -> [[String]] {
    var scalars = Array(text.unicodeScalars)[...]
    guard scalars.popFirst() == "\u{FEFF}" else { throw Malformed() }
    var rows: [[String]] = []
    var row: [String] = []
    while !scalars.isEmpty {
      row.append(try field(from: &scalars))
      switch scalars.popFirst() {
      case ",": break
      case "\r":
        guard scalars.popFirst() == "\n" else { throw Malformed() }
        rows.append(row)
        row = []
      default: throw Malformed()
      }
    }
    guard row.isEmpty else { throw Malformed() }
    return rows
  }

  private static func field(from scalars: inout ArraySlice<Unicode.Scalar>) throws -> String {
    var field = String.UnicodeScalarView()
    guard scalars.first == "\"" else {
      while let next = scalars.first, next != ",", next != "\r" {
        guard next != "\"", next != "\n" else { throw Malformed() }
        field.append(next)
        scalars.removeFirst()
      }
      return String(field)
    }
    scalars.removeFirst()
    while let next = scalars.popFirst() {
      if next == "\"" {
        guard scalars.first == "\"" else { return String(field) }
        scalars.removeFirst()
      }
      field.append(next)
    }
    throw Malformed()
  }
}

/// The JSON file, read with the system's parser.
struct JSONExport: Decodable {
  struct Record: Decodable {
    var hourStart: String
    var appName: String?
    var appBundleId: String?
    var processName: String?
    var executablePath: String?
    var bytesIn: Int64
    var bytesOut: Int64
  }

  var version: Int
  var exportedAt: String
  var records: [Record]

  init(_ text: String) throws { try self.init(Data(text.utf8)) }

  init(_ data: Data) throws {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    self = try decoder.decode(JSONExport.self, from: data)
  }
}
