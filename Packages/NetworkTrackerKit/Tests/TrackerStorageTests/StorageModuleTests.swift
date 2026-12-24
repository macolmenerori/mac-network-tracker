import Foundation
import GRDB
import Testing
import TrackerCore
import TrackerTestSupport

struct StorageModuleTests {
  @Test func databaseLibraryWorks() throws {
    let queue = try DatabaseQueue()
    let answer = try queue.read { try Int.fetchOne($0, sql: "SELECT 40 + 2") }
    #expect(answer == 42)
  }

  /// The in-memory store stands in for the database, so it must follow the same contract.
  @Test func inMemoryStoreFollowsTheContract() async throws {
    let store = InMemoryUsageStore()
    let process = ProcessIdentity(
      key: "name:curl", processName: "curl", executablePath: nil, app: nil)
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let end = start.addingTimeInterval(3600)
    func usage(_ hour: Date, _ received: Int64) -> HourlyUsage {
      HourlyUsage(process: process, hourStart: hour, bytes: ByteCount(received: received, sent: 0))
    }

    try await store.add([usage(end, 7)])
    try await store.add([usage(start, 1)])
    try await store.add([usage(start, 2)])

    let firstHour = try await store.usage(in: DateInterval(start: start, end: end))
    #expect(firstHour == [usage(start, 3)])

    var all: [HourlyUsage] = []
    for try await record in store.allUsage() { all.append(record) }
    #expect(all == [usage(start, 3), usage(end, 7)])
  }
}
