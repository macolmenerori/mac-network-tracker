import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerStorage

struct UsageExporterTests {
  private struct TestError: Error {}

  private let folder: TemporaryFolder
  private var target: URL { folder.url.appending(path: "usage") }

  init() throws { folder = try TemporaryFolder() }

  @Test func exportsAnEmptyHistory() async throws {
    let store = InMemoryUsageStore()
    try await exporter(store).export(.csv, to: target)
    let rows = try CSV.rows(in: readText(target))
    #expect(
      rows == [
        [
          "hour_start", "app_name", "app_bundle_id", "process_name", "executable_path", "bytes_in",
          "bytes_out",
        ]
      ])

    try await exporter(store).export(.json, to: target)
    let export = try JSONExport(Data(contentsOf: target))
    #expect(export.version == 1)
    #expect(export.exportedAt == "2027-01-15T10:00:00+01:00")
    #expect(export.records.isEmpty)
  }

  /// Enough records for several chunks and several database pages.
  @Test func bothFormatsMatchTheDatabase() async throws {
    let file = TemporaryDatabase()
    let database = try file.open()
    let names = ["curl", "Example 🦊, Inc.", "=1+1", "line\nbreak"]
    try await database.add(
      (0..<1000).flatMap { number in
        names.map { usage(tool($0), hour(number), 5_000_000_000 + Int64(number), Int64(number)) }
      })
    let records = try await database.records()
    #expect(records.count == 4000)

    try await exporter(database).export(.csv, to: target)
    let rows = try CSV.rows(in: readText(target)).dropFirst()
    #expect(rows.map { Int64($0[5]) } == records.map(\.bytes.received))
    #expect(rows.map { Int64($0[6]) } == records.map(\.bytes.sent))
    #expect(
      rows.map(\.[3]) == records.map { $0.process.processName.replacing("=1+1", with: "'=1+1") })
    let dates = try rows.map { try Date($0[0], strategy: .iso8601) }
    #expect(dates == records.map(\.hourStart))

    try await exporter(database).export(.json, to: target)
    let export = try JSONExport(Data(contentsOf: target))
    #expect(export.records.map(\.bytesIn) == records.map(\.bytes.received))
    #expect(export.records.map(\.bytesOut) == records.map(\.bytes.sent))
    #expect(export.records.map(\.processName) == records.map(\.process.processName))
    #expect(export.records.map(\.hourStart) == rows.map(\.[0]))
  }

  @Test(arguments: ExportFormat.allCases)
  func aFailureHalfwayKeepsTheExistingFile(format: ExportFormat) async throws {
    try Data("old".utf8).write(to: target)
    // Enough records that a part of them has already been written.
    let store = StreamStore { index in
      guard index < 5000 else { throw TestError() }
      return usage(tool("curl"), hour(index), 1)
    }
    await #expect(throws: TestError.self) { try await exporter(store).export(format, to: target) }
    #expect(try readText(target) == "old")
    #expect(try folder.contents() == ["usage"])
  }

  @Test(arguments: ExportFormat.allCases)
  func aCancellationKeepsTheExistingFile(format: ExportFormat) async throws {
    try Data("old".utf8).write(to: target)
    // Never ends by itself.
    let store = StreamStore { index in
      if index == 5000 { withUnsafeCurrentTask { $0?.cancel() } }
      return usage(tool("curl"), hour(index), 1)
    }
    let (exporter, target) = (exporter(store), target)
    await Task {
      _ = await #expect(throws: CancellationError.self) {
        try await exporter.export(format, to: target)
      }
    }.value
    #expect(try readText(target) == "old")
    #expect(try folder.contents() == ["usage"])
  }

  private func exporter(_ store: any UsageStoring) -> UsageExporter {
    UsageExporter(store: store, timeZone: { madrid }, now: { hour(1) })
  }
}

/// Produces records on demand.
private struct StreamStore: UsageStoring {
  private actor Counter {
    private var count = 0
    func next() -> Int {
      defer { count += 1 }
      return count
    }
  }

  let record: @Sendable (Int) throws -> HourlyUsage

  func add(_ usage: [HourlyUsage]) async throws {}
  func usage(in interval: DateInterval) async throws -> [HourlyUsage] { [] }
  func allUsage() -> AsyncThrowingStream<HourlyUsage, any Error> {
    let counter = Counter()
    return AsyncThrowingStream { try await record(counter.next()) }
  }
}
