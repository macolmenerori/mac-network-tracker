import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerCore

/// Madrid is two hours ahead of UTC in summer, so its day starts at 22:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct TrackingEngineTests {
  // MARK: - Counting

  @Test func countsUsageAndSpeed() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    #expect(try await harness.snapshot.status == .starting)
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true, sample("curl", 1000, 100))
    #expect(try await harness.snapshot.status == .running)
    #expect(try await harness.snapshot.apps.isEmpty)

    try await harness.batch("2026-06-15T10:00:02Z", sample("curl", 1500, 120))
    let snapshot = try await harness.snapshot
    #expect(snapshot.day == (try date("2026-06-14T22:00:00Z")))
    #expect(snapshot.bytes == ByteCount(received: 500, sent: 20))
    #expect(snapshot.speed == ByteRate(received: 250, sent: 10))
    snapshot.expectConsistentTotals()
  }

  @Test func addsUpProcessesWithTheSameIdentity() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    let (network, main) = (helper("Network", of: "Brave"), helper("Main", of: "Brave"))
    await harness.identifier.set(network, name: "Brave H")
    await harness.identifier.set(main, name: "Brave")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.batch(
      "2026-06-15T10:00:01Z", sample("Brave H", 100, pid: 1), sample("Brave H", 20, pid: 2),
      sample("Brave", 3, pid: 3))

    let snapshot = try await harness.snapshot
    #expect(snapshot.apps.count == 1)
    #expect(snapshot.received == ["Network": 120, "Main": 3])
    #expect(snapshot.apps.first?.processes.first?.speed == ByteRate(received: 120, sent: 0))
    snapshot.expectConsistentTotals()
  }

  @Test func restartOfNettopDoesNotCountTwice() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true, sample("curl", 1000))
    try await harness.batch("2026-06-15T10:00:01Z", sample("curl", 1100))
    await harness.collector.send(.interrupted(message: "Retrying"))
    try await harness.batch("2026-06-15T10:00:03Z", startsSession: true, sample("curl", 5000))
    #expect(try await harness.snapshot.received == ["curl": 100])
    #expect(try await harness.snapshot.speed == .zero)
    try await harness.batch("2026-06-15T10:00:04Z", sample("curl", 5001))
    #expect(try await harness.snapshot.received == ["curl": 101])
  }

  @Test func looksUpIdentitiesOncePerProcessAndAfterARestartedCounter() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.identifier.set(tool("first"), name: "python")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true, sample("python", 100))
    try await harness.batch("2026-06-15T10:00:01Z", sample("python", 150))
    try await harness.batch("2026-06-15T10:00:02Z")
    try await harness.batch("2026-06-15T10:00:03Z", sample("python", 160))
    #expect(await harness.identifier.lookups.count == 1)

    // The PID was reused by another program with the same name.
    await harness.identifier.set(tool("second"), name: "python")
    try await harness.batch("2026-06-15T10:00:04Z", sample("python", 7))
    #expect(await harness.identifier.lookups.count == 2)
    #expect(try await harness.snapshot.received == ["first": 60, "second": 7])
  }

  // MARK: - Saving

  @Test func savesAfter60Seconds() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.expectingSave {
      try await harness.batch("2026-06-15T10:00:59Z", sample("curl", 10))
      try await harness.batch("2026-06-15T10:01:00Z", sample("curl", 30))
    }
    // One save with both amounts: the batch after 59 s did not cause one.
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 30])
    try await harness.expectingSave {
      try await harness.batch("2026-06-15T10:01:59Z", sample("curl", 31))
      try await harness.batch("2026-06-15T10:02:00Z", sample("curl", 32))
    }
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 32])
    #expect(try await harness.snapshot.received == ["curl": 32])
  }

  @Test func clockThatWasSetBackDoesNotStopSaving() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:50:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:50:00Z", startsSession: true)
    try await harness.batch("2026-06-15T10:10:00Z", sample("curl", 10))
    try await harness.expectingSave {
      try await harness.batch("2026-06-15T10:11:00Z", sample("curl", 20))
    }
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 20])
  }

  @Test func savesWhenTheHourChanges() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:59:50Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:59:50Z", startsSession: true)
    try await harness.batch("2026-06-15T10:59:59Z", sample("curl", 10))
    try await harness.expectingSave {
      try await harness.batch("2026-06-15T11:00:00Z", sample("curl", 15))
    }
    #expect(
      await harness.savedReceived == [
        "curl 2026-06-15T10:00:00Z": 10, "curl 2026-06-15T11:00:00Z": 5,
      ])
    #expect(try await harness.snapshot.received == ["curl": 15])
  }

  @Test func failedSaveIsRepeatedWithoutLossOrDuplicates() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.batch("2026-06-15T10:00:01Z", sample("curl", 10))
    await harness.store.failNextAdd(with: TestError())
    await #expect(throws: TestError.self) { try await harness.engine.save() }
    #expect(await harness.store.allRecords.isEmpty)
    #expect(try await harness.snapshot.received == ["curl": 10])

    try await harness.batch("2026-06-15T10:00:02Z", sample("curl", 15))
    try await harness.engine.save()
    try await harness.engine.save()
    #expect(await harness.store.addCount == 2)
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 15])
    #expect(try await harness.snapshot.received == ["curl": 15])
  }

  @Test func countingContinuesDuringASlowSave() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    await harness.store.addGate.close()
    try await harness.batch("2026-06-15T10:01:00Z", sample("curl", 10))
    await harness.waitForSave(number: 1)
    try await harness.batch("2026-06-15T10:01:01Z", sample("curl", 15))
    #expect(try await harness.snapshot.received == ["curl": 15])
    // Due while the first save is still running.
    try await harness.batch("2026-06-15T10:02:00Z", sample("curl", 17))
    await harness.store.addGate.open()

    try await harness.engine.save()
    #expect(await harness.store.addCount == 2)
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 17])
    #expect(try await harness.snapshot.received == ["curl": 17])
  }

  @Test func usageDuringASlowSaveThatFailsIsKept() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    await harness.store.addGate.close()
    await harness.store.failNextAdd(with: TestError())
    try await harness.batch("2026-06-15T10:01:00Z", sample("curl", 10))
    await harness.waitForSave(number: 1)
    try await harness.batch("2026-06-15T10:01:01Z", sample("curl", 15))
    await harness.store.addGate.open()

    try await harness.engine.save()
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 15])
    #expect(try await harness.snapshot.received == ["curl": 15])
  }

  // MARK: - Days and time zones

  @Test func midnightSavesTheOldDayAndStartsAnEmptyList() async throws {
    let harness = try EngineHarness(at: "2026-06-15T21:59:50Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T21:59:50Z", startsSession: true)
    try await harness.batch("2026-06-15T21:59:59Z", sample("curl", 10), sample("ssh", 1, pid: 2))
    try await harness.expectingSave {
      try await harness.batch(
        "2026-06-15T22:00:00Z", sample("curl", 14), sample("ssh", 1, pid: 2))
    }
    #expect(
      await harness.savedReceived == [
        "curl 2026-06-15T21:00:00Z": 10, "ssh 2026-06-15T21:00:00Z": 1,
        "curl 2026-06-15T22:00:00Z": 4,
      ])
    let snapshot = try await harness.snapshot
    #expect(snapshot.day == (try date("2026-06-15T22:00:00Z")))
    #expect(snapshot.received == ["curl": 4])
  }

  @Test func midnightDuringASlowSave() async throws {
    let harness = try EngineHarness(at: "2026-06-15T21:58:30Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T21:58:30Z", startsSession: true)
    await harness.store.addGate.close()
    try await harness.batch("2026-06-15T21:59:30Z", sample("curl", 10))
    await harness.waitForSave(number: 1)
    try await harness.batch("2026-06-15T21:59:59Z", sample("curl", 12))
    try await harness.batch("2026-06-15T22:00:01Z", sample("curl", 15))
    #expect(try await harness.snapshot.received == ["curl": 3])
    await harness.store.addGate.open()

    try await harness.engine.save()
    #expect(
      await harness.savedReceived == [
        "curl 2026-06-15T21:00:00Z": 12, "curl 2026-06-15T22:00:00Z": 3,
      ])
    #expect(try await harness.snapshot.received == ["curl": 3])
  }

  @Test func shortDayInSpring() async throws {
    // Clocks go from 02:00 to 03:00 at 01:00 UTC, and the day lasts 23 hours.
    let harness = try EngineHarness(at: "2026-03-29T00:59:00Z")
    await harness.engine.start()
    try await harness.batch("2026-03-29T00:59:00Z", startsSession: true)
    try await harness.batch("2026-03-29T00:59:59Z", sample("curl", 1))
    try await harness.batch("2026-03-29T01:00:00Z", sample("curl", 3))
    try await harness.batch("2026-03-29T21:59:59Z", sample("curl", 7))
    #expect(try await harness.snapshot.received == ["curl": 7])
    #expect(try await harness.snapshot.day == (try date("2026-03-28T23:00:00Z")))
    try await harness.batch("2026-03-29T22:00:00Z", sample("curl", 15))
    #expect(try await harness.snapshot.received == ["curl": 8])
    try await harness.engine.save()
    #expect(
      await harness.savedReceived == [
        "curl 2026-03-29T00:00:00Z": 1, "curl 2026-03-29T01:00:00Z": 2,
        "curl 2026-03-29T21:00:00Z": 4, "curl 2026-03-29T22:00:00Z": 8,
      ])
  }

  @Test func repeatedHourInAutumn() async throws {
    // Clocks go from 03:00 back to 02:00 at 01:00 UTC, and the day lasts 25 hours.
    let harness = try EngineHarness(at: "2026-10-25T00:30:00Z")
    await harness.engine.start()
    try await harness.batch("2026-10-25T00:30:00Z", startsSession: true)
    try await harness.batch("2026-10-25T00:59:59Z", sample("curl", 1))
    try await harness.batch("2026-10-25T01:30:00Z", sample("curl", 3))
    try await harness.batch("2026-10-25T22:59:59Z", sample("curl", 7))
    #expect(try await harness.snapshot.received == ["curl": 7])
    try await harness.batch("2026-10-25T23:00:00Z", sample("curl", 15))
    #expect(try await harness.snapshot.received == ["curl": 8])
    try await harness.engine.save()
    #expect(
      await harness.savedReceived == [
        "curl 2026-10-25T00:00:00Z": 1, "curl 2026-10-25T01:00:00Z": 2,
        "curl 2026-10-25T22:00:00Z": 4, "curl 2026-10-25T23:00:00Z": 8,
      ])
  }

  @Test func timeZoneChangeOnTheSameDateReloadsTheDay() async throws {
    let store = InMemoryUsageStore()
    // 00:30 in Madrid, but 23:30 on the day before in London.
    try await store.add([
      HourlyUsage(
        process: tool("early"), hourStart: try date("2026-06-14T22:00:00Z"),
        bytes: ByteCount(received: 100, sent: 0))
    ])
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z", store: store)
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.batch("2026-06-15T10:00:01Z", sample("curl", 10))
    #expect(try await harness.snapshot.received == ["early": 100, "curl": 10])

    try harness.setZone("Europe/London")
    try await harness.expectingSave {
      try await harness.batch("2026-06-15T10:00:02Z", sample("curl", 12))
    }
    #expect(try await harness.snapshot.received == ["curl": 12])
    #expect(try await harness.snapshot.day == (try date("2026-06-14T23:00:00Z")))
  }

  @Test func timeZoneChangeToThePreviousDateBringsBackItsUsage() async throws {
    let harness = try EngineHarness(at: "2026-06-15T21:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T21:00:00Z", startsSession: true)
    try await harness.batch("2026-06-15T21:00:01Z", sample("curl", 10))
    try await harness.batch("2026-06-16T01:00:00Z", sample("curl", 15))
    try await harness.engine.save()
    #expect(try await harness.snapshot.received == ["curl": 5])

    // 03:00 on the 16th in Madrid is 21:00 on the 15th in New York.
    try harness.setZone("America/New_York")
    try await harness.expectingSave {
      try await harness.batch("2026-06-16T01:00:01Z", sample("curl", 16))
    }
    #expect(try await harness.snapshot.received == ["curl": 16])
    #expect(try await harness.snapshot.day == (try date("2026-06-15T04:00:00Z")))
  }

  // MARK: - Loading

  @Test func continuesAfterARelaunch() async throws {
    let first = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await first.engine.start()
    try await first.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await first.batch("2026-06-15T10:00:01Z", sample("curl", 10))
    await first.engine.stop()

    let second = try EngineHarness(at: "2026-06-15T10:00:30Z", store: first.store)
    await second.engine.start()
    #expect(try await second.snapshot.received == ["curl": 10])
    #expect(try await second.snapshot.status == .starting)
    try await second.batch("2026-06-15T10:00:30Z", startsSession: true, sample("curl", 900))
    try await second.batch("2026-06-15T10:00:31Z", sample("curl", 905))
    #expect(try await second.snapshot.received == ["curl": 15])
    await second.engine.stop()
    #expect(await second.savedReceived == ["curl 2026-06-15T10:00:00Z": 15])
  }

  @Test func failedLoadIsRepeatedWithTheNextSave() async throws {
    let store = InMemoryUsageStore()
    try await store.add([
      HourlyUsage(
        process: tool("ssh"), hourStart: try date("2026-06-15T09:00:00Z"),
        bytes: ByteCount(received: 100, sent: 0))
    ])
    await store.failNextRead(with: TestError())
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z", store: store)
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.batch("2026-06-15T10:00:01Z", sample("curl", 10))
    #expect(try await harness.snapshot.received == ["curl": 10])

    try await harness.expectingSave {
      try await harness.batch("2026-06-15T10:01:00Z", sample("curl", 15))
    }
    #expect(try await harness.snapshot.received == ["ssh": 100, "curl": 15])
    try await harness.engine.save()
    #expect(try await harness.snapshot.received == ["ssh": 100, "curl": 15])
  }

  // MARK: - Interruptions

  @Test func interruptionKeepsTotalsAndSaves() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.batch("2026-06-15T10:00:01Z", sample("curl", 10))
    #expect(try await harness.snapshot.speed != .zero)
    try await harness.expectingSave {
      await harness.collector.send(.interrupted(message: "Retrying"))
    }
    let snapshot = try await harness.snapshot
    #expect(snapshot.status == .interrupted(message: "Retrying"))
    #expect(snapshot.speed == .zero)
    #expect(snapshot.received == ["curl": 10])
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 10])
  }

  @Test func interruptionAcrossMidnightStartsANewDay() async throws {
    let harness = try EngineHarness(at: "2026-06-15T21:59:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T21:59:00Z", startsSession: true)
    try await harness.batch("2026-06-15T21:59:01Z", sample("curl", 10))
    try harness.setNow("2026-06-15T22:00:10Z")
    await harness.collector.send(.interrupted(message: "Retrying"))
    try await harness.engine.save()
    #expect(try await harness.snapshot.apps.isEmpty)
    #expect(try await harness.snapshot.day == (try date("2026-06-15T22:00:00Z")))
    #expect(await harness.savedReceived == ["curl 2026-06-15T21:00:00Z": 10])
  }

  // MARK: - Starting and stopping

  @Test func startingAndStoppingTwiceIsHarmless() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.stop()
    await harness.engine.start()
    await harness.engine.start()
    #expect(harness.collector.fake.startCount == 1)
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.batch("2026-06-15T10:00:01Z", sample("curl", 10))

    await harness.engine.stop()
    await harness.engine.stop()
    #expect(harness.collector.fake.cancellationCount == 1)
    #expect(await harness.store.addCount == 1)
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 10])
    let snapshot = try await harness.snapshot
    #expect(snapshot.status == .starting)
    #expect(snapshot.speed == .zero)
    #expect(snapshot.received == ["curl": 10])
  }

  @Test func startsAgainAfterStopping() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    try await harness.batch("2026-06-15T10:00:01Z", sample("curl", 10))
    await harness.store.failNextAdd(with: TestError())
    await harness.engine.stop()

    await harness.engine.start()
    #expect(harness.collector.fake.startCount == 2)
    try await harness.batch("2026-06-15T10:00:05Z", startsSession: true, sample("curl", 50))
    try await harness.batch("2026-06-15T10:00:06Z", sample("curl", 51))
    try await harness.engine.save()
    #expect(try await harness.snapshot.received == ["curl": 11])
    #expect(await harness.savedReceived == ["curl 2026-06-15T10:00:00Z": 11])
  }

  @Test func stoppingDuringTheFirstLoadLeavesNoReader() async throws {
    let store = SlowLoadStore()
    let collector = FakeCollector()
    let engine = TrackingEngine(
      collector: collector, identifier: FakeIdentifier(), store: store,
      calendar: { Calendar(identifier: .gregorian) }, now: { .distantPast })
    let start = Task { await engine.start() }
    await store.waitUntilLoading()
    let stop = Task { await engine.stop() }
    // `stop()` publishes nothing new here, so give it a chance to run before the load ends.
    for _ in 0..<100 { await Task.yield() }
    await store.finishLoading()
    await stop.value
    await start.value
    #expect(collector.startCount == collector.cancellationCount)
  }

  // MARK: - Consumers

  @Test func slowConsumersGetTheNewestSnapshot() async throws {
    let harness = try EngineHarness(at: "2026-06-15T10:00:00Z")
    await harness.engine.start()
    var first = await harness.engine.snapshots().makeAsyncIterator()
    var second = await harness.engine.snapshots().makeAsyncIterator()
    #expect(await second.next()?.status == .starting)

    try await harness.batch("2026-06-15T10:00:00Z", startsSession: true)
    for second in 1...5 {
      try await harness.batch("2026-06-15T10:00:0\(second)Z", sample("curl", Int64(second)))
    }
    #expect(await first.next()?.received == ["curl": 5])
    #expect(await second.next()?.received == ["curl": 5])

    try await harness.batch("2026-06-15T10:00:06Z", sample("curl", 6))
    #expect(await first.next()?.received == ["curl": 6])
  }
}

/// Holds back the first load.
private actor SlowLoadStore: UsageStoring {
  private var loading: CheckedContinuation<Void, Never>?
  private var observer: CheckedContinuation<Void, Never>?
  private var isFinished = false

  func waitUntilLoading() async {
    guard loading == nil else { return }
    await withCheckedContinuation { observer = $0 }
  }

  func finishLoading() {
    isFinished = true
    loading?.resume()
    loading = nil
  }

  func add(_ usage: [HourlyUsage]) async throws {}

  func usage(in interval: DateInterval) async throws -> [HourlyUsage] {
    guard !isFinished else { return [] }
    await withCheckedContinuation { continuation in
      loading = continuation
      observer?.resume()
      observer = nil
    }
    return []
  }

  nonisolated func allUsage() -> AsyncThrowingStream<HourlyUsage, any Error> {
    AsyncThrowingStream { $0.finish() }
  }
}
