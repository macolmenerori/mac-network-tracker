import Foundation
import Testing
import TrackerCore

@testable import TrackerStorage

struct ExportEncodingTests {
  private let helper = ProcessIdentity(
    key: "app:com.example.app|Helper", processName: "Helper",
    executablePath: "/Applications/Example.app/Contents/MacOS/Helper",
    app: AppIdentity(
      bundleID: "com.example.app", name: "Example", path: "/Applications/Example.app")
  )
  private let unknown = ProcessIdentity(
    key: "name:gone", processName: "gone", executablePath: nil, app: nil)
  // 2027-01-15 08:00 UTC.
  private let start = hour(0)

  // MARK: - Layout

  @Test func csvLayout() {
    #expect(
      text(.csv, [usage(helper, start, 1, 2), usage(unknown, start, 3, 4)])
        == "\u{FEFF}hour_start,app_name,app_bundle_id,process_name,executable_path,bytes_in,bytes_out\r\n"
        + "2027-01-15T09:00:00+01:00,Example,com.example.app,Helper,"
        + "/Applications/Example.app/Contents/MacOS/Helper,1,2\r\n"
        + "2027-01-15T09:00:00+01:00,,,gone,,3,4\r\n")
  }

  @Test func jsonLayout() {
    #expect(
      text(.json, [usage(helper, start, 1, 2), usage(unknown, start, 3, 4)]) == """
        {"version":1,"exported_at":"2027-01-15T10:00:00+01:00","records":[
        {"hour_start":"2027-01-15T09:00:00+01:00","app_name":"Example",\
        "app_bundle_id":"com.example.app","process_name":"Helper",\
        "executable_path":"/Applications/Example.app/Contents/MacOS/Helper",\
        "bytes_in":1,"bytes_out":2},
        {"hour_start":"2027-01-15T09:00:00+01:00","app_name":null,"app_bundle_id":null,\
        "process_name":"gone","executable_path":null,"bytes_in":3,"bytes_out":4}
        ]}

        """)
  }

  // MARK: - Text

  static let difficultNames = [
    "a,b", "say \"hi\"", "\"", "line\nbreak", "line\rbreak", "line\r\nbreak", "Example 🦊 é",
    // A quote and a comma that Swift combines with the accent into another character.
    "\"\u{301},\u{301}", "back\\slash", "tab\tbell\u{7}nul\u{0}", "/slash", "", "it's", "a=b",
    "\u{2028}",
  ]

  @Test(arguments: difficultNames)
  func csvKeepsText(name: String) throws {
    let rows = try CSV.rows(in: text(.csv, [usage(process(name), start, 1)]))
    #expect(rows.count == 2)
    #expect(rows.last?.count == 7)
    #expect(rows.last.map { Array($0[3].unicodeScalars) } == Array(name.unicodeScalars))
  }

  @Test(arguments: difficultNames + formulas)
  func jsonKeepsText(name: String) throws {
    let export = try JSONExport(text(.json, [usage(process(name), start, 1)]))
    #expect(
      export.records.map { $0.processName.map { Array($0.unicodeScalars) } }
        == [Array(name.unicodeScalars)])
  }

  static let formulas = [
    "=1+1", "+1", "-1", "@SUM(A1)", "=\u{301}1", "\t=1", "\r=1", "\r\n=1", "  =1", "\u{A0}=1",
    "=HYPERLINK(\"http://example.com\",\"x\")",
  ]

  @Test(arguments: formulas)
  func csvDisarmsFormulas(name: String) throws {
    let app = AppIdentity(bundleID: name, name: name, path: "/x.app")
    let process = ProcessIdentity(key: "x", processName: name, executablePath: name, app: app)
    let rows = try CSV.rows(in: text(.csv, [usage(process, start, 1)]))
    #expect(rows.last.map { Array($0[1...4]) } == Array(repeating: "'" + name, count: 4))
  }

  // MARK: - Dates

  @Test(arguments: [
    ("Europe/Madrid", "2026-12-23T16:00:00Z", "2026-12-23T17:00:00+01:00"),
    ("Europe/Madrid", "2026-07-23T15:00:00Z", "2026-07-23T17:00:00+02:00"),
    // The clock shows 02:00 twice when daylight saving time ends.
    ("Europe/Madrid", "2026-10-25T00:00:00Z", "2026-10-25T02:00:00+02:00"),
    ("Europe/Madrid", "2026-10-25T01:00:00Z", "2026-10-25T02:00:00+01:00"),
    ("America/St_Johns", "2026-12-23T20:30:00Z", "2026-12-23T17:00:00-03:30"),
    ("GMT", "2026-12-23T17:00:00Z", "2026-12-23T17:00:00Z"),
  ])
  func datesHaveTheLocalOffset(zone: String, date: String, expected: String) throws {
    var dates = DateText(timeZone: try #require(TimeZone(identifier: zone)))
    #expect(dates.text(for: try Date(date, strategy: .iso8601)) == expected)
  }

  @Test func theDateChangesWithTheHour() throws {
    let rows = try CSV.rows(
      in: text(.csv, [0, 0, 1, 0].map { usage(unknown, hour($0), 1) }))
    #expect(
      rows.dropFirst().map(\.[0]) == [
        "2027-01-15T09:00:00+01:00", "2027-01-15T09:00:00+01:00", "2027-01-15T10:00:00+01:00",
        "2027-01-15T09:00:00+01:00",
      ])
  }

  private func process(_ name: String) -> ProcessIdentity {
    ProcessIdentity(key: "name:\(name)", processName: name, executablePath: nil, app: nil)
  }

  private func text(_ format: ExportFormat, _ records: [HourlyUsage]) -> String {
    var encoder = format.makeEncoder(exportedAt: hour(1), timeZone: madrid)
    var text = encoder.header
    for record in records { text += encoder.encode(record) }
    return text + encoder.footer
  }
}
