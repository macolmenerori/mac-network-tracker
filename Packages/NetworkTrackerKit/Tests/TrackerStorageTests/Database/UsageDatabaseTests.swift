import Foundation
import GRDB
import Testing
import TrackerCore

@testable import TrackerStorage

struct UsageDatabaseTests {
  private let file = TemporaryDatabase()

  // MARK: - Saving

  @Test func addsToExistingRecords() async throws {
    let database = try file.open()
    try await database.add([usage(tool("curl"), hour(0), 1, 10)])
    try await database.add([
      usage(tool("curl"), hour(0), 2, 20), usage(tool("curl"), hour(0), 4, 40),
      usage(tool("curl"), hour(1), 8, 80),
    ])
    #expect(
      try await database.records() == [
        usage(tool("curl"), hour(0), 7, 70), usage(tool("curl"), hour(1), 8, 80),
      ])
  }

  @Test func keepsValuesAboveFourGigabytes() async throws {
    let database = try file.open()
    try await database.add([usage(tool("curl"), hour(0), 5_000_000_000, 6_000_000_000)])
    try await database.add([usage(tool("curl"), hour(0), 5_000_000_000, 6_000_000_000)])
    #expect(
      try await database.records() == [
        usage(tool("curl"), hour(0), 10_000_000_000, 12_000_000_000)
      ])
  }

  @Test func keepsEveryIdentityField() async throws {
    let identities = [
      ProcessIdentity(
        key: "app:com.example.app|Helper", processName: "Helper",
        executablePath: "/Applications/Example.app/Contents/MacOS/Helper",
        app: AppIdentity(
          bundleID: "com.example.app", name: "Example 🦊", path: "/Applications/Example.app")),
      ProcessIdentity(
        key: "app:/Applications/Plain.app|Plain", processName: "Plain",
        executablePath: "/Applications/Plain.app/Contents/MacOS/Plain",
        app: AppIdentity(bundleID: nil, name: "Plain", path: "/Applications/Plain.app")),
      tool("curl"),
      ProcessIdentity(key: "name:gone", processName: "gone", executablePath: nil, app: nil),
    ]
    let database = try file.open()
    try await database.add(identities.map { usage($0, hour(0), 1) })
    #expect(try await database.records().map(\.process) == identities)
  }

  @Test func updatesProcessDetails() async throws {
    func identity(name: String, path: String) -> ProcessIdentity {
      ProcessIdentity(
        key: "app:com.example.app|Helper", processName: "Helper",
        executablePath: "\(path)/Contents/MacOS/Helper",
        app: AppIdentity(bundleID: "com.example.app", name: name, path: path))
    }
    let new = identity(name: "New", path: "/Applications/New.app")
    let database = try file.open()
    try await database.add([
      usage(identity(name: "Old", path: "/Applications/Old.app"), hour(0), 1)
    ])
    try await database.add([usage(new, hour(1), 2)])

    #expect(try await database.records() == [usage(new, hour(0), 1), usage(new, hour(1), 2)])
    let processCount = try await file.connect().read {
      try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM process")
    }
    #expect(processCount == 1)
  }

  @Test(arguments: [ByteCount(received: -1, sent: 0), ByteCount(received: 0, sent: -1)])
  func rejectsNegativeValues(bytes: ByteCount) async throws {
    let database = try file.open()
    let invalid = HourlyUsage(process: tool("bad"), hourStart: hour(0), bytes: bytes)
    await #expect(throws: UsageDatabaseError.negativeByteCount(processKey: tool("bad").key)) {
      try await database.add([usage(tool("curl"), hour(0), 1), invalid])
    }
    #expect(try await database.records().isEmpty)
  }

  @Test func savesNothingWhenOneRecordFails() async throws {
    let database = try file.open()
    try await database.add([usage(tool("curl"), hour(0), 1)])
    let connection = try file.connect()
    try await connection.write {
      try $0.execute(
        sql: """
          CREATE TRIGGER fail BEFORE INSERT ON usage_hourly WHEN NEW.bytes_in = 666
          BEGIN SELECT RAISE(ABORT, 'test'); END
          """)
    }

    let changes = [
      usage(tool("curl"), hour(0), 2), usage(tool("ssh"), hour(0), 4),
      usage(tool("git"), hour(0), 666),
    ]
    await #expect(throws: DatabaseError.self) { try await database.add(changes) }
    #expect(try await database.records() == [usage(tool("curl"), hour(0), 1)])
    let names = try await connection.read {
      try String.fetchAll($0, sql: "SELECT process_name FROM process")
    }
    #expect(names == ["curl"])

    try await connection.write { try $0.execute(sql: "DROP TRIGGER fail") }
    try await database.add(changes)
    #expect(try await database.records().map(\.bytes.received) == [3, 4, 666])
  }

  @Test func savesWhenTheCallerIsCancelled() async throws {
    let database = try file.open()
    try await Task {
      withUnsafeCurrentTask { $0?.cancel() }
      try await database.add([usage(tool("curl"), hour(0), 1)])
    }.value
    #expect(try await database.records() == [usage(tool("curl"), hour(0), 1)])
  }

  // MARK: - Opening

  @Test func keepsDataAfterReopening() async throws {
    try await file.open().add([usage(tool("curl"), hour(0), 1)])
    let database = try file.open()
    try await database.add([usage(tool("curl"), hour(0), 2)])
    #expect(try await database.records() == [usage(tool("curl"), hour(0), 3)])
  }

  @Test func refusesFilesFromNewerVersions() async throws {
    try await file.open().add([usage(tool("curl"), hour(0), 1)])
    let connection = try file.connect()
    try await connection.write {
      try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v999')")
    }
    #expect(throws: UsageDatabaseError.createdByNewerVersion) { try file.open() }

    try await connection.write {
      try $0.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'v999'")
    }
    #expect(try await file.open().records() == [usage(tool("curl"), hour(0), 1)])
  }

  // MARK: - Reading

  @Test func intervalIncludesItsStartAndExcludesItsEnd() async throws {
    let database = try file.open()
    try await database.add((0..<4).map { usage(tool("curl"), hour($0), Int64($0)) })

    func hours(from start: Date, to end: Date) async throws -> [Date] {
      try await database.usage(in: DateInterval(start: start, end: end)).map(\.hourStart)
    }
    #expect(try await hours(from: hour(1), to: hour(3)) == [hour(1), hour(2)])
    // Fractions of a second must not be rounded away.
    let late = 0.5
    #expect(
      try await hours(from: hour(1) + late, to: hour(3) + late) == [hour(2), hour(3)])
    #expect(try await hours(from: hour(1), to: hour(1)).isEmpty)
    #expect(try await hours(from: hour(10), to: hour(20)).isEmpty)
  }

  @Test func emptyDatabaseHasNoRecords() async throws {
    #expect(try await file.open().records().isEmpty)
  }

  /// 12 records: some pages end in the middle of an hour, and some sizes divide 12 exactly.
  @Test(arguments: [1, 2, 5, 11, 12, 13])
  func readsEveryRecordOnceAndInOrder(pageSize: Int) async throws {
    let expected = (0..<4).flatMap { number in
      ["curl", "ssh", "git"].map { usage(tool($0), hour(number), Int64(number)) }
    }
    let database = try file.open()
    // Creates the processes in the expected order, then saves the hours newest first.
    try await database.add(Array(expected.prefix(3)))
    try await database.add(expected.dropFirst(3).reversed())
    #expect(try await database.records(pageSize: pageSize) == expected)
  }

  @Test func savesDuringAnUnfinishedRead() async throws {
    let database = try file.open()
    try await database.add((0..<4).map { usage(tool("curl"), hour($0), 1) })

    var iterator = database.allUsage(pageSize: 2).makeAsyncIterator()
    var records = [try await iterator.next()]
    try await database.add([usage(tool("curl"), hour(3), 1), usage(tool("curl"), hour(4), 1)])
    while let record = try await iterator.next() { records.append(record) }

    // Later pages show the new save, which proves that they are read only when needed.
    #expect(records.map(\.?.hourStart) == (0..<5).map(hour))
    #expect(records.map(\.?.bytes.received) == [1, 1, 1, 2, 1])
  }

  @Test func cancellingTheConsumerStopsTheRead() async throws {
    let database = try file.open()
    try await database.add((0..<10).map { usage(tool("curl"), hour($0), 1) })
    let count = await Task {
      var count = 0
      do {
        for try await _ in database.allUsage(pageSize: 2) {
          count += 1
          if count == 3 { withUnsafeCurrentTask { $0?.cancel() } }
        }
      } catch {}
      return count
    }.value
    #expect(count == 3)
  }
}
