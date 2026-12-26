import Foundation
import Testing

@testable import TrackerCore

struct UsageLedgerTests {
  private static let start = Date(timeIntervalSince1970: 1_800_000_000)
  private static let day = DateInterval(start: start, duration: 86_400)
  private static let tomorrow = DateInterval(start: day.end, duration: 86_400)

  private var ledger = UsageLedger(day: day)
  private let hour = start

  private func bytes(_ received: Int64) -> ByteCount { ByteCount(received: received, sent: 1) }

  private var received: [String: Int64] {
    Dictionary(
      uniqueKeysWithValues: ledger.today.map { ($0.process.processName, $0.bytes.received) })
  }

  @Test mutating func usageStaysTheSameWhileItIsSaved() {
    ledger.add(bytes(10), of: tool("curl"), hourStart: hour)
    #expect(received == ["curl": 10])
    let saving = ledger.beginSave()
    #expect(saving == [HourlyUsage(process: tool("curl"), hourStart: hour, bytes: bytes(10))])
    #expect(received == ["curl": 10])
    ledger.add(bytes(5), of: tool("curl"), hourStart: hour)
    #expect(received == ["curl": 15])
    ledger.finishSave(succeeded: true)
    #expect(received == ["curl": 15])
    let unsaved = ledger.beginSave()
    #expect(unsaved.map(\.bytes) == [bytes(5)])
  }

  @Test mutating func failedSaveIsMergedWithNewerUsage() {
    ledger.add(bytes(10), of: tool("curl"), hourStart: hour)
    _ = ledger.beginSave()
    ledger.add(bytes(5), of: tool("curl"), hourStart: hour)
    ledger.finishSave(succeeded: false)
    #expect(received == ["curl": 15])
    let unsaved = ledger.beginSave()
    #expect(unsaved.map(\.bytes) == [ByteCount(received: 15, sent: 2)])
  }

  @Test mutating func savesEachHourSeparately() {
    ledger.add(bytes(1), of: tool("curl"), hourStart: hour)
    ledger.add(bytes(2), of: tool("curl"), hourStart: hour + 3600)
    #expect(received == ["curl": 3])
    let unsaved = ledger.beginSave()
    #expect(Set(unsaved.map(\.hourStart)) == [hour, hour + 3600])
  }

  @Test mutating func dayIncludesItsStartAndExcludesItsEnd() {
    ledger.add(bytes(1), of: tool("before"), hourStart: Self.day.start - 3600)
    ledger.add(bytes(1), of: tool("first"), hourStart: Self.day.start)
    ledger.add(bytes(1), of: tool("last"), hourStart: Self.day.end - 3600)
    ledger.add(bytes(1), of: tool("after"), hourStart: Self.day.end)
    #expect(Set(received.keys) == ["first", "last"])
  }

  @Test mutating func newDayIsEmptyButKeepsUnsavedUsage() {
    ledger.add(bytes(1), of: tool("saved"), hourStart: hour)
    _ = ledger.beginSave()
    ledger.finishSave(succeeded: true)
    let didLoad = ledger.finishLoad([], of: Self.day)
    #expect(didLoad)
    ledger.add(bytes(2), of: tool("curl"), hourStart: hour)
    _ = ledger.beginSave()
    ledger.add(bytes(3), of: tool("ssh"), hourStart: hour)

    ledger.setDay(Self.tomorrow)
    #expect(received.isEmpty)
    #expect(ledger.needsLoad)
    ledger.finishSave(succeeded: true)
    #expect(received.isEmpty)
    let unsaved = ledger.beginSave()
    #expect(unsaved.map(\.process) == [tool("ssh")])
  }

  @Test mutating func settingTheSameDayChangesNothing() {
    let didLoad = ledger.finishLoad([], of: Self.day)
    #expect(didLoad)
    ledger.add(bytes(1), of: tool("curl"), hourStart: hour)
    ledger.setDay(Self.day)
    #expect(!ledger.needsLoad)
    #expect(received == ["curl": 1])
  }

  @Test mutating func loadReplacesSavedUsageAndKeepsUnsavedUsage() {
    ledger.add(bytes(10), of: tool("curl"), hourStart: hour)
    _ = ledger.beginSave()
    ledger.finishSave(succeeded: true)
    ledger.add(bytes(5), of: tool("curl"), hourStart: hour)

    // The store holds 100 from an earlier launch, and the 10 from above.
    let stored = [
      HourlyUsage(process: tool("curl"), hourStart: hour, bytes: bytes(60)),
      HourlyUsage(process: tool("curl"), hourStart: hour + 3600, bytes: bytes(50)),
      HourlyUsage(process: tool("ssh"), hourStart: hour, bytes: bytes(7)),
    ]
    let didLoad = ledger.finishLoad(stored, of: Self.day)
    #expect(didLoad)
    #expect(!ledger.needsLoad)
    #expect(received == ["curl": 115, "ssh": 7])
  }

  @Test mutating func loadForAnotherDayIsIgnored() {
    ledger.setDay(Self.tomorrow)
    let stored = [HourlyUsage(process: tool("curl"), hourStart: hour, bytes: bytes(60))]
    let didLoad = ledger.finishLoad(stored, of: Self.day)
    #expect(!didLoad)
    #expect(ledger.needsLoad)
    #expect(received.isEmpty)
  }

  @Test mutating func newestIdentityWins() {
    var updated = tool("curl")
    updated.processName = "curl 2"
    ledger.add(bytes(1), of: updated, hourStart: hour)
    let stored = [HourlyUsage(process: tool("curl"), hourStart: hour, bytes: bytes(1))]
    let didLoad = ledger.finishLoad(stored, of: Self.day)
    #expect(didLoad)
    #expect(received == ["curl 2": 2])
  }

  @Test mutating func zeroUsageIsNotRecorded() {
    ledger.add(.zero, of: tool("curl"), hourStart: hour)
    #expect(ledger.today.isEmpty)
    let unsaved = ledger.beginSave()
    #expect(unsaved.isEmpty)
  }
}
