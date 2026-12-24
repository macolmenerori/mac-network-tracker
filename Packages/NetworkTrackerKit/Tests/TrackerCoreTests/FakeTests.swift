import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

/// The fakes are shared by every later task, so their promises are tested too.
struct FakeTests {
  private struct TestError: Error {}

  private let curl = ProcessIdentity(
    key: "path:/usr/bin/curl", processName: "curl", executablePath: "/usr/bin/curl", app: nil)
  private let hour = Date(timeIntervalSince1970: 1_800_000_000)

  private func usage(_ received: Int64) -> HourlyUsage {
    HourlyUsage(process: curl, hourStart: hour, bytes: ByteCount(received: received, sent: 1))
  }

  @Test func collectorKeepsEarlyEventsInOrder() async {
    let collector = FakeCollector()
    let batch = SampleBatch(date: hour, startsSession: true, samples: [])
    collector.send(.interrupted(message: "early"))
    let events = collector.events()
    collector.send(batch)
    collector.finish()

    var received: [CollectorEvent] = []
    for await event in events { received.append(event) }
    #expect(received == [.interrupted(message: "early"), .batch(batch)])
    #expect(collector.startCount == 1)
    #expect(collector.cancellationCount == 0)
  }

  @Test func collectorRecordsCancellation() async {
    let collector = FakeCollector()
    let events = collector.events()
    let consumer = Task { for await _ in events {} }
    consumer.cancel()
    await consumer.value
    #expect(collector.cancellationCount == 1)
  }

  @Test func collectorKeepsEventsSentAfterACancellation() async {
    let collector = FakeCollector()
    let cancelled = collector.events()
    let consumer = Task { for await _ in cancelled {} }
    consumer.cancel()
    await consumer.value

    collector.send(.interrupted(message: "between"))
    let events = collector.events()
    // Ends the stream, so that a lost event fails the test instead of blocking it.
    collector.finish()

    var received: [CollectorEvent] = []
    for await event in events { received.append(event) }
    #expect(received == [.interrupted(message: "between")])
  }

  @Test func lateCancellationKeepsTheNewerConsumer() async {
    let collector = FakeCollector()
    let older = collector.events()
    let newer = collector.events()
    let consumer = Task { for await _ in older {} }
    consumer.cancel()
    await consumer.value
    #expect(collector.cancellationCount == 1)

    collector.send(.interrupted(message: "after"))
    collector.finish()

    var received: [CollectorEvent] = []
    for await event in newer { received.append(event) }
    #expect(received == [.interrupted(message: "after")])
  }

  @Test func identifierPrefersTheExactProcess() async {
    let identifier = FakeIdentifier(["curl": curl])
    var other = curl
    other.key = "path:/opt/curl"
    await identifier.set(other, name: "curl", pid: 2)

    #expect(await identifier.identity(pid: 1, nettopName: "curl") == curl)
    #expect(await identifier.identity(pid: 2, nettopName: "curl") == other)
    #expect(await identifier.identity(pid: 3, nettopName: "ssh").key == "name:ssh")
    #expect(await identifier.lookups.map(\.pid) == [1, 2, 3])
  }

  @Test func storeFailsOnceWithoutSaving() async throws {
    let store = InMemoryUsageStore()
    await store.failNextAdd(with: TestError())
    await #expect(throws: TestError.self) { try await store.add([usage(10)]) }
    #expect(await store.allRecords.isEmpty)
    try await store.add([usage(10)])
    #expect(await store.allRecords == [usage(10)])
    #expect(await store.addCount == 2)
  }

  @Test func storeCanBePausedDuringASave() async throws {
    let store = InMemoryUsageStore()
    await store.addGate.close()
    async let save: Void = store.add([usage(10)])
    await store.addGate.waitUntilBlocked()
    #expect(await store.allRecords.isEmpty)
    await store.addGate.open()
    try await save
    #expect(await store.allRecords == [usage(10)])
  }

  @Test func trackerGivesASlowConsumerTheNewestSnapshot() async {
    let tracker = FakeTracker()
    let first = await tracker.snapshots()
    let second = await tracker.snapshots()
    #expect(await tracker.consumerCount == 2)

    var snapshot = TodaySnapshot(
      day: hour, status: .running, bytes: .zero, speed: .zero, apps: [])
    await tracker.send(snapshot)
    snapshot.bytes = ByteCount(received: 1, sent: 1)
    await tracker.send(snapshot)

    for stream in [first, second] {
      var iterator = stream.makeAsyncIterator()
      #expect(await iterator.next() == snapshot)
    }
  }

  @Test func trackerFailsOneSave() async throws {
    let tracker = FakeTracker()
    await tracker.failNextSave(with: TestError())
    await #expect(throws: TestError.self) { try await tracker.save() }
    try await tracker.save()
    #expect(await tracker.saveCount == 2)
  }

  @Test func exporterRecordsRequestsAndFailsOnce() async throws {
    let exporter = FakeExporter()
    let url = URL(filePath: "/tmp/usage.csv")
    await exporter.failNextExport(with: TestError())
    await #expect(throws: TestError.self) { try await exporter.export(.csv, to: url) }
    try await exporter.export(.json, to: url)
    #expect(await exporter.requests.map(\.format) == [.csv, .json])
  }

  @MainActor @Test func loginItemKeepsItsStatusWhenAChangeFails() throws {
    let loginItem = FakeLoginItem()
    try loginItem.setEnabled(true)
    #expect(loginItem.status == .enabled)
    loginItem.changeError = TestError()
    #expect(throws: TestError.self) { try loginItem.setEnabled(false) }
    #expect(loginItem.status == .enabled)
    #expect(loginItem.requestedValues == [true, false])
  }
}
