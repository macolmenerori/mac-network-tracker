import Foundation
import GRDB
import TrackerCore

/// The usage history in an SQLite file.
public final class UsageDatabase: UsageStoring {
  private let pool: DatabasePool

  /// Opens the file, creating it and its folder if needed. Works synchronously, so call it off
  /// the main actor.
  public init(url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

    var configuration = Configuration()
    // Another program, such as a database browser, may lock the file for a moment.
    configuration.busyMode = .timeout(5)
    pool = try DatabasePool(path: url.path(percentEncoded: false), configuration: configuration)

    let migrator = UsageSchema.migrator
    // GRDB ignores unknown migrations, so an old app would write to a schema it does not know.
    guard try !pool.read(migrator.hasBeenSuperseded) else {
      throw UsageDatabaseError.createdByNewerVersion
    }
    try migrator.migrate(pool)
  }

  public func add(_ usage: [HourlyUsage]) async throws {
    guard !usage.isEmpty else { return }
    if let invalid = usage.first(where: { $0.bytes.received < 0 || $0.bytes.sent < 0 }) {
      throw UsageDatabaseError.negativeByteCount(processKey: invalid.process.key)
    }
    // GRDB rolls back when the calling task is cancelled. A task of its own lets the last save
    // before quitting finish.
    try await Task { [pool] in
      try await pool.write { db in
        for item in usage { try Self.add(item, to: db) }
      }
    }.value
  }

  public func usage(in interval: DateInterval) async throws -> [HourlyUsage] {
    // Bound as real numbers: SQLite compares them exactly, so nothing needs rounding.
    let start = interval.start.timeIntervalSince1970
    let end = interval.end.timeIntervalSince1970
    return try await pool.read { db in
      try Row.fetchAll(
        db,
        sql: """
          \(Self.selectUsage)
          WHERE u.hour_start >= ? AND u.hour_start < ?
          ORDER BY u.hour_start, u.process_id
          """, arguments: [start, end]
      ).map(Self.usage(from:))
    }
  }

  public func allUsage() -> AsyncThrowingStream<HourlyUsage, any Error> {
    allUsage(pageSize: 1000)
  }

  func allUsage(pageSize: Int) -> AsyncThrowingStream<HourlyUsage, any Error> {
    // Reads a page only when the consumer asks for it. Yielding into a continuation would
    // buffer the whole history in memory when the consumer is slow.
    let reader = PagedReader(pool: pool, pageSize: pageSize)
    return AsyncThrowingStream { try await reader.next() }
  }

  // MARK: - SQL

  private static let selectUsage = """
    SELECT u.process_id, u.hour_start, u.bytes_in, u.bytes_out, p.identity_key, p.process_name,
      p.executable_path, p.app_bundle_id, p.app_name, p.app_path
    FROM usage_hourly u JOIN process p ON p.id = u.process_id
    """

  private static func add(_ item: HourlyUsage, to db: Database) throws {
    let process = item.process
    let processID = try Int64.fetchOne(
      db.cachedStatement(
        sql: """
          INSERT INTO process
            (identity_key, process_name, executable_path, app_bundle_id, app_name, app_path)
          VALUES (?, ?, ?, ?, ?, ?)
          ON CONFLICT(identity_key) DO UPDATE SET
            process_name = excluded.process_name,
            executable_path = excluded.executable_path,
            app_bundle_id = excluded.app_bundle_id,
            app_name = excluded.app_name,
            app_path = excluded.app_path
          RETURNING id
          """),
      arguments: [
        process.key, process.processName, process.executablePath, process.app?.bundleID,
        process.app?.name, process.app?.path,
      ])

    try db.cachedStatement(
      sql: """
        INSERT INTO usage_hourly (process_id, hour_start, bytes_in, bytes_out)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(process_id, hour_start) DO UPDATE SET
          bytes_in = bytes_in + excluded.bytes_in,
          bytes_out = bytes_out + excluded.bytes_out
        """
    ).execute(arguments: [
      processID, Int64(item.hourStart.timeIntervalSince1970.rounded(.down)),
      item.bytes.received, item.bytes.sent,
    ])
  }

  private static func usage(from row: Row) -> HourlyUsage {
    var app: AppIdentity?
    if let name: String = row["app_name"], let path: String = row["app_path"] {
      app = AppIdentity(bundleID: row["app_bundle_id"], name: name, path: path)
    }
    let hourStart: Int64 = row["hour_start"]
    return HourlyUsage(
      process: ProcessIdentity(
        key: row["identity_key"], processName: row["process_name"],
        executablePath: row["executable_path"], app: app),
      hourStart: Date(timeIntervalSince1970: TimeInterval(hourStart)),
      bytes: ByteCount(received: row["bytes_in"], sent: row["bytes_out"]))
  }

  // MARK: - Paging

  /// Reads all records with one short read per page, so that saves can go on in between.
  private actor PagedReader {
    private struct Position {
      var hourStart = Int64.min
      var processID = Int64.min
    }

    private let pool: DatabasePool
    private let pageSize: Int
    private var page: [HourlyUsage] = []
    private var nextIndex = 0
    private var position = Position()
    private var isLastPage = false

    init(pool: DatabasePool, pageSize: Int) {
      self.pool = pool
      self.pageSize = pageSize
    }

    func next() async throws -> HourlyUsage? {
      if nextIndex == page.count {
        guard !isLastPage else { return nil }
        try await readPage()
        guard !page.isEmpty else { return nil }
      }
      defer { nextIndex += 1 }
      return page[nextIndex]
    }

    private func readPage() async throws {
      let (after, limit) = (position, pageSize)
      let (records, last) = try await pool.read { db in
        let rows = try Row.fetchAll(
          db,
          sql: """
            \(UsageDatabase.selectUsage)
            WHERE (u.hour_start, u.process_id) > (?, ?)
            ORDER BY u.hour_start, u.process_id
            LIMIT ?
            """, arguments: [after.hourStart, after.processID, limit])
        let last = rows.last.map {
          Position(hourStart: $0["hour_start"], processID: $0["process_id"])
        }
        return (rows.map(UsageDatabase.usage(from:)), last)
      }
      page = records
      nextIndex = 0
      isLastPage = records.count < limit
      if let last { position = last }
    }
  }
}
