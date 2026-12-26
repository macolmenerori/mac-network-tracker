import Foundation
import Synchronization
import Testing
import TrackerCore

@testable import TrackerCollector

/// Hands each launched session to the test, which plays the part of `nettop`.
private final class FakeNettop: Sendable {
  final class Session: NettopSession {
    let send: @Sendable (NettopOutput) -> Void
    private let stops = Mutex(0)
    private let onStop: @Sendable () -> Void

    init(send: @escaping @Sendable (NettopOutput) -> Void, onStop: @escaping @Sendable () -> Void) {
      self.send = send
      self.onStop = onStop
    }

    var stopCount: Int { stops.withLock { $0 } }

    func stop() async {
      stops.withLock { $0 += 1 }
      onStop()
    }

    func write(_ text: String, at date: Date = Date(timeIntervalSince1970: 0)) {
      send(.bytes(Array(text.utf8), date))
    }
  }

  private let failures: Mutex<Int>
  let launched: AsyncStream<Session>
  let stopped: AsyncStream<Void>
  private let launchedContinuation: AsyncStream<Session>.Continuation
  private let stoppedContinuation: AsyncStream<Void>.Continuation

  init(failingLaunches: Int = 0) {
    failures = Mutex(failingLaunches)
    (launched, launchedContinuation) = AsyncStream.makeStream()
    (stopped, stoppedContinuation) = AsyncStream.makeStream()
  }

  func launch(_ onOutput: @escaping @Sendable (NettopOutput) -> Void) throws -> any NettopSession {
    let fails = failures.withLock { count in
      defer { count = max(0, count - 1) }
      return count > 0
    }
    if fails { throw NettopLaunchError(operation: "test", code: EAGAIN) }
    let session = Session(send: onOutput) { [stoppedContinuation] in stoppedContinuation.yield() }
    launchedContinuation.yield(session)
    return session
  }
}

@Suite(.timeLimit(.minutes(1)))
struct NettopSupervisorTests {
  private let header = "time,,bytes_in,bytes_out,\n"
  private let interrupted = CollectorEvent.interrupted(
    message: "Network usage is temporarily unavailable. Retrying…")
  private let clock = ManualClock()
  /// When the supervisor first notices a missing header. It fails the session 1 s later.
  private let headerLimit: Duration = .seconds(9)

  private func collector(_ nettop: FakeNettop) -> NettopCollector {
    NettopCollector(launch: { try nettop.launch($0) }, clock: clock)
  }

  private func batch(_ event: CollectorEvent?) -> SampleBatch? {
    if case .batch(let batch) = event { batch } else { nil }
  }

  @Test func silenceFinishesABatch() async throws {
    let nettop = FakeNettop()
    var events = collector(nettop).events().makeAsyncIterator()
    var sessions = nettop.launched.makeAsyncIterator()
    let session = try #require(await sessions.next())

    session.write(header + "t,a.1,1,1,\n" + header + "t,a.1,5,5,\n")
    #expect(batch(await events.next())?.startsSession == true)

    await clock.waitForSleeper(until: .milliseconds(100))
    clock.advance(by: .milliseconds(100))
    let second = batch(await events.next())
    #expect(second?.startsSession == false)
    #expect(second?.samples.map(\.counters.received) == [5])
  }

  @Test func restartsAfterAnExitWithANewBaseline() async throws {
    let nettop = FakeNettop()
    var events = collector(nettop).events().makeAsyncIterator()
    var sessions = nettop.launched.makeAsyncIterator()
    let first = try #require(await sessions.next())

    first.write(header + "t,a.1,1,1,\n" + header + "t,a.1,5,5,\n")
    #expect(batch(await events.next())?.startsSession == true)
    first.send(.exited(reason: "signal 9"))
    // Rows that had already arrived are not lost.
    #expect(batch(await events.next())?.samples.map(\.counters.received) == [5])
    #expect(await events.next() == interrupted)

    await clock.waitForSleeper(until: .seconds(1))
    #expect(first.stopCount == 1)
    clock.advance(by: .seconds(1))
    let second = try #require(await sessions.next())
    second.write(header + header)
    #expect(batch(await events.next())?.startsSession == true)
  }

  @Test func restartsAfterTenSecondsWithoutAHeader() async throws {
    let nettop = FakeNettop()
    var events = collector(nettop).events().makeAsyncIterator()
    var sessions = nettop.launched.makeAsyncIterator()
    let session = try #require(await sessions.next())
    await clock.waitForSleeper(until: headerLimit)

    // A header at 8 s moves the limit to 18 s.
    clock.advance(by: .seconds(8))
    session.write(header)
    await clock.waitForSleeper(until: .seconds(8) + headerLimit)
    clock.advance(by: .seconds(9))
    await clock.waitForSleeper(until: .seconds(18))
    #expect(session.stopCount == 0)
    // Rows without a header do not count as life.
    session.write("t,a.1,1,1,\n")
    clock.advance(by: .seconds(1))

    #expect(await events.next() == interrupted)
    await clock.waitForSleeper(until: .seconds(19))
    #expect(session.stopCount == 1)
  }

  /// Returns a session that received its first header at 1 s. The clock then jumps to 16 s, as
  /// if the app had been stopped while `nettop` kept running.
  private func sessionAfterAPause(_ nettop: FakeNettop) async throws -> FakeNettop.Session {
    var sessions = nettop.launched.makeAsyncIterator()
    let session = try #require(await sessions.next())
    await clock.waitForSleeper(until: headerLimit)
    clock.advance(by: .seconds(1))
    session.write(header)
    await clock.waitForSleeper(until: .seconds(1) + headerLimit)
    clock.advance(by: .seconds(15))
    await clock.waitForSleeper(until: .seconds(17))
    #expect(session.stopCount == 0)
    return session
  }

  @Test func aPausedAppDoesNotRestartNettop() async throws {
    let nettop = FakeNettop()
    var events = collector(nettop).events().makeAsyncIterator()
    let session = try await sessionAfterAPause(nettop)

    session.write(header)
    #expect(try #require(batch(await events.next())).startsSession)
    session.write(header)
    #expect(try #require(batch(await events.next())).startsSession == false)
    #expect(session.stopCount == 0)
  }

  @Test func aStuckNettopIsStillFoundAfterAPause() async throws {
    let nettop = FakeNettop()
    var events = collector(nettop).events().makeAsyncIterator()
    let session = try await sessionAfterAPause(nettop)

    clock.advance(by: .seconds(1))
    #expect(await events.next() == interrupted)
    await clock.waitForSleeper(until: .seconds(18))
    #expect(session.stopCount == 1)
  }

  @Test func failedLaunchesWaitLongerEachTime() async throws {
    let nettop = FakeNettop(failingLaunches: 3)
    var events = collector(nettop).events().makeAsyncIterator()
    var elapsed: Duration = .zero
    for delay in [1, 2, 4] {
      #expect(await events.next() == interrupted)
      elapsed += .seconds(delay)
      await clock.waitForSleeper(until: elapsed)
      clock.advance(by: .seconds(delay))
    }
    var sessions = nettop.launched.makeAsyncIterator()
    #expect(await sessions.next() != nil)
  }

  @Test func oneMinuteOfOutputResetsTheDelay() async throws {
    let nettop = FakeNettop(failingLaunches: 3)
    var events = collector(nettop).events().makeAsyncIterator()
    var elapsed: Duration = .zero
    for delay in [1, 2, 4] {
      #expect(await events.next() == interrupted)
      elapsed += .seconds(delay)
      await clock.waitForSleeper(until: elapsed)
      clock.advance(by: .seconds(delay))
    }

    var sessions = nettop.launched.makeAsyncIterator()
    let session = try #require(await sessions.next())
    // One second later, so that the limit set by the header differs from the one set at launch.
    await clock.waitForSleeper(until: elapsed + headerLimit)
    clock.advance(by: .seconds(1))
    elapsed += .seconds(1)
    session.write(header)
    await clock.waitForSleeper(until: elapsed + headerLimit)
    for _ in 0..<12 {
      clock.advance(by: .seconds(5))
      elapsed += .seconds(5)
      session.write(header)
      #expect(batch(await events.next()) != nil)
      await clock.waitForSleeper(until: elapsed + headerLimit)
    }
    session.send(.exited(reason: "exit code 0"))
    #expect(batch(await events.next()) != nil)
    #expect(await events.next() == interrupted)
    await clock.waitForSleeper(until: elapsed + .seconds(1))
  }

  /// The collector's clock pauses during sleep, while the dates of the output move on.
  @Test func sleepingDoesNotRestartTheSession() async throws {
    let nettop = FakeNettop()
    var events = collector(nettop).events().makeAsyncIterator()
    var sessions = nettop.launched.makeAsyncIterator()
    let session = try #require(await sessions.next())
    let evening = Date(timeIntervalSince1970: 1_000)
    let morning = evening + 8 * 3600

    session.write(header, at: evening)
    session.write(header, at: morning)
    #expect(batch(await events.next())?.date == evening)
    session.write(header, at: morning + 1)
    let afterWaking = batch(await events.next())
    #expect(afterWaking?.date == morning)
    #expect(afterWaking?.startsSession == false)
    #expect(session.stopCount == 0)
  }

  @Test func cancellingTheConsumerStopsNettop() async throws {
    let nettop = FakeNettop()
    let events = collector(nettop).events()
    let consumer = Task { for await _ in events {} }
    var sessions = nettop.launched.makeAsyncIterator()
    let session = try #require(await sessions.next())

    consumer.cancel()
    var stops = nettop.stopped.makeAsyncIterator()
    #expect(await stops.next() != nil)
    #expect(session.stopCount == 1)
  }

  @Test func cancellingDuringTheRestartDelayPreventsTheRestart() async throws {
    let nettop = FakeNettop()
    let finished = AsyncStream<Void>.makeStream()
    let supervisor = NettopSupervisor(
      launch: { try nettop.launch($0) }, clock: clock, onEvent: { _ in })
    let task = Task {
      await supervisor.run()
      finished.continuation.yield()
    }
    var sessions = nettop.launched.makeAsyncIterator()
    try #require(await sessions.next()).send(.exited(reason: "exit code 0"))
    await clock.waitForSleeper(until: .seconds(1))

    task.cancel()
    var finishes = finished.stream.makeAsyncIterator()
    #expect(await finishes.next() != nil)
  }
}
