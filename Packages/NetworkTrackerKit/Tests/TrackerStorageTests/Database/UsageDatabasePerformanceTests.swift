import Foundation
import Testing
import TrackerCore

@testable import TrackerStorage

/// Slow, so it runs only with `PERFORMANCE_TESTS=1`.
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["PERFORMANCE_TESTS"] == "1"),
  .timeLimit(.minutes(5)))
struct UsageDatabasePerformanceTests {
  @Test func readsOneDayQuickly() async throws {
    let file = TemporaryDatabase()
    let processes = (0..<200).map { tool("tool-\($0)") }
    let database = try file.open()
    for first in stride(from: 0, to: 2500, by: 100) {
      try await database.add(
        (first..<first + 100).flatMap { number in
          processes.map { usage($0, hour(number), 1, 1) }
        })
    }

    // A new connection, so that nothing is in SQLite's own cache.
    let reopened = try file.open()
    let clock = ContinuousClock()
    for run in 1...5 {
      let start = clock.now
      let day = try await reopened.usage(
        in: DateInterval(start: hour(1200), end: hour(1224)))
      let duration = clock.now - start
      print("One day, run \(run): \(day.count) records in \(duration)")
      #expect(day.count == 4800)
      #expect(duration < .milliseconds(100))
    }

    let start = clock.now
    var count = 0
    for try await _ in reopened.allUsage() { count += 1 }
    print("All usage: \(count) records in \(clock.now - start)")
    #expect(count == 500_000)
  }
}
