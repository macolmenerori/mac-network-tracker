import Foundation
import Testing

@testable import TrackerCore

struct SnapshotBuilderTests {
  private func snapshot(
    _ usage: [(ProcessIdentity, Int64)], speeds: [String: ByteRate] = [:]
  ) -> TodaySnapshot {
    SnapshotBuilder.snapshot(
      day: .distantPast, status: .running,
      usage: usage.map { (process: $0, bytes: ByteCount(received: $1, sent: 0)) }, speeds: speeds)
  }

  @Test func processesOfOneAppShareARow() throws {
    let (main, network) = (helper("Main", of: "Brave"), helper("Network", of: "Brave"))
    let snapshot = snapshot(
      [(main, 10), (tool("curl"), 50), (network, 90)],
      speeds: [
        main.key: ByteRate(received: 1, sent: 2), network.key: ByteRate(received: 4, sent: 8),
      ])

    #expect(snapshot.apps.map(\.name) == ["Brave", "curl"])
    let brave = try #require(snapshot.apps.first)
    #expect(brave.id == main.groupKey)
    #expect(brave.appPath == "/Applications/Brave.app")
    #expect(brave.processes.map(\.process) == [network, main])
    #expect(brave.speed == ByteRate(received: 5, sent: 10))
    #expect(snapshot.speed == ByteRate(received: 5, sent: 10))
    #expect(snapshot.apps.last?.appPath == nil)
    #expect(snapshot.bytes == ByteCount(received: 150, sent: 0))
    snapshot.expectConsistentTotals()
  }

  @Test func unusedAppsAndProcessesAreLeftOut() {
    let snapshot = snapshot([
      (helper("Main", of: "Brave"), 10), (helper("Idle", of: "Brave"), 0), (tool("curl"), 0),
    ])
    #expect(snapshot.received == ["Main": 10])
  }

  @Test func equalTotalsAreSortedByNameThenKey() {
    var otherCurl = tool("curl")
    otherCurl.key = "path:/opt/curl"
    let usage: [(ProcessIdentity, Int64)] = [
      (tool("ssh"), 5), (otherCurl, 5), (tool("zsh"), 6), (tool("curl"), 5),
    ]
    let expected = ["path:/bin/zsh", "path:/bin/curl", "path:/opt/curl", "path:/bin/ssh"]
    #expect(snapshot(usage).apps.map(\.id) == expected)
    #expect(snapshot(usage.reversed()).apps.map(\.id) == expected)
  }

  @Test func emptyUsageGivesAnEmptySnapshot() {
    let snapshot = snapshot([])
    #expect(snapshot.apps.isEmpty)
    #expect(snapshot.bytes == .zero)
    #expect(snapshot.speed == .zero)
  }
}
