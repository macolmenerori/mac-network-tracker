import Foundation
import GRDB
import TrackerCore

@testable import TrackerStorage

/// A temporary folder for one database file. Deleted with the object.
final class TemporaryDatabase {
  let folder: URL
  /// In a subfolder that does not exist yet.
  var url: URL { folder.appending(path: "new folder/usage.sqlite") }

  init() {
    folder = FileManager.default.temporaryDirectory
      .appending(path: "UsageDatabaseTests-\(UUID().uuidString)", directoryHint: .isDirectory)
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  func open() throws -> UsageDatabase { try UsageDatabase(url: url) }

  /// A second connection, to look at or change the file behind the back of `UsageDatabase`.
  func connect() throws -> DatabaseQueue {
    try DatabaseQueue(path: url.path(percentEncoded: false))
  }
}

func tool(_ name: String) -> ProcessIdentity {
  ProcessIdentity(
    key: "path:/usr/bin/\(name)", processName: name, executablePath: "/usr/bin/\(name)", app: nil)
}

/// The start of an hour, counted from a fixed one.
func hour(_ number: Int) -> Date {
  Date(timeIntervalSince1970: 1_800_000_000 + Double(number) * 3600)
}

func usage(
  _ process: ProcessIdentity, _ hourStart: Date, _ received: Int64, _ sent: Int64 = 0
) -> HourlyUsage {
  HourlyUsage(
    process: process, hourStart: hourStart, bytes: ByteCount(received: received, sent: sent))
}

extension UsageDatabase {
  func records(pageSize: Int = 1000) async throws -> [HourlyUsage] {
    var records: [HourlyUsage] = []
    for try await record in allUsage(pageSize: pageSize) { records.append(record) }
    return records
  }
}
