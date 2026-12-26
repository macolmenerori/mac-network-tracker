import Foundation
import Synchronization
import Testing
import TrackerTestSupport

@testable import TrackerCore

struct TestError: Error {}

func date(_ text: String) throws -> Date {
  try Date(text, strategy: .iso8601)
}

func sample(_ name: String, _ received: Int64, _ sent: Int64 = 0, pid: Int32 = 1) -> ProcessSample {
  ProcessSample(pid: pid, name: name, counters: ByteCount(received: received, sent: sent))
}

func tool(_ name: String) -> ProcessIdentity {
  ProcessIdentity(
    key: "path:/bin/\(name)", processName: name, executablePath: "/bin/\(name)", app: nil)
}

func helper(_ name: String, of app: String) -> ProcessIdentity {
  ProcessIdentity(
    key: "app:com.example.\(app)|\(name)", processName: name, executablePath: nil,
    app: AppIdentity(bundleID: "com.example.\(app)", name: app, path: "/Applications/\(app).app"))
}

extension TodaySnapshot {
  /// Received bytes of each process, by process name.
  var received: [String: Int64] {
    Dictionary(
      apps.flatMap(\.processes).map { ($0.process.processName, $0.bytes.received) },
      uniquingKeysWith: +)
  }

  func expectConsistentTotals(sourceLocation: SourceLocation = #_sourceLocation) {
    func sum(_ values: [ByteCount]) -> ByteCount { values.reduce(.zero, +) }
    #expect(bytes == sum(apps.map(\.bytes)), sourceLocation: sourceLocation)
    for app in apps {
      #expect(app.bytes == sum(app.processes.map(\.bytes)), sourceLocation: sourceLocation)
    }
  }
}

/// Wraps `FakeCollector` and knows when the engine has finished handling an event: that is when
/// it asks for the next one. Tests need no sleeps this way.
final class SteppingCollector: UsageCollecting {
  private struct State {
    var isHandling = false
    var sent = 0
    var handled = 0
    var waiting: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    mutating func finishEvent() -> [CheckedContinuation<Void, Never>] {
      if isHandling { handled += 1 }
      isHandling = false
      let ready = waiting.filter { $0.count <= handled }
      waiting.removeAll { $0.count <= handled }
      return ready.map(\.continuation)
    }
  }

  let fake = FakeCollector()
  private let state = Mutex(State())

  func events() -> AsyncStream<CollectorEvent> {
    let events = fake.events()
    finishEvent()
    return AsyncStream { [self] in
      finishEvent()
      for await event in events {
        state.withLock { $0.isHandling = true }
        return event
      }
      return nil
    }
  }

  private func finishEvent() {
    for continuation in state.withLock({ $0.finishEvent() }) { continuation.resume() }
  }

  /// Returns once the engine has handled the event.
  func send(_ event: CollectorEvent) async {
    let count = state.withLock { state in
      state.sent += 1
      return state.sent
    }
    fake.send(event)
    await withCheckedContinuation { continuation in
      let isHandled = state.withLock { state in
        if state.handled >= count { return true }
        state.waiting.append((count, continuation))
        return false
      }
      if isHandled { continuation.resume() }
    }
  }
}

/// An engine with fakes, whose clock follows the batches.
final class EngineHarness: Sendable {
  let collector = SteppingCollector()
  let identifier = FakeIdentifier()
  let store: InMemoryUsageStore
  let engine: TrackingEngine
  private let time: Time

  private final class Time: Sendable {
    let date: Mutex<Date>
    let calendar: Mutex<Calendar>

    init(date: Date, calendar: Calendar) {
      self.date = Mutex(date)
      self.calendar = Mutex(calendar)
    }
  }

  init(
    at start: String, zone: String = "Europe/Madrid",
    store: InMemoryUsageStore = InMemoryUsageStore()
  ) throws {
    let time = Time(date: try date(start), calendar: try Self.calendar(zone))
    self.time = time
    self.store = store
    engine = TrackingEngine(
      collector: collector, identifier: identifier, store: store,
      calendar: { time.calendar.withLock { $0 } }, now: { time.date.withLock { $0 } })
  }

  private static func calendar(_ zone: String) throws -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    return calendar
  }

  func setZone(_ zone: String) throws {
    let calendar = try Self.calendar(zone)
    time.calendar.withLock { $0 = calendar }
  }

  func setNow(_ text: String) throws {
    let date = try date(text)
    time.date.withLock { $0 = date }
  }

  /// Sends a batch and waits until it is counted.
  func batch(_ text: String, startsSession: Bool = false, _ samples: ProcessSample...) async throws
  {
    try setNow(text)
    await collector.send(
      .batch(
        SampleBatch(date: try date(text), startsSession: startsSession, samples: samples)))
  }

  /// Runs `action`, which must make the engine save by itself, and waits until that is done.
  func expectingSave(
    sourceLocation: SourceLocation = #_sourceLocation, _ action: () async throws -> Void
  ) async throws {
    let count = await store.addCount
    try await action()
    await waitForSave(number: count + 1, sourceLocation: sourceLocation)
    try await engine.save()
    #expect(await store.addCount == count + 1, sourceLocation: sourceLocation)
  }

  /// Waits until the engine has started its save with this number. Gives up after a while, so that
  /// a missing save fails the test instead of blocking it.
  func waitForSave(number: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0..<100_000 {
      if await store.addCount >= number { return }
      await Task.yield()
    }
    Issue.record("The engine did not save", sourceLocation: sourceLocation)
  }

  var snapshot: TodaySnapshot {
    get async throws {
      var iterator = await engine.snapshots().makeAsyncIterator()
      return try #require(await iterator.next())
    }
  }

  /// Saved received bytes, by process name and hour in UTC.
  var savedReceived: [String: Int64] {
    get async {
      let records = await store.allRecords
      return Dictionary(
        records.map {
          ("\($0.process.processName) \($0.hourStart.formatted(.iso8601))", $0.bytes.received)
        }, uniquingKeysWith: +)
    }
  }
}
