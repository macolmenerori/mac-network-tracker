import Darwin
import Foundation
import Synchronization
import Testing
import TrackerCore

@testable import TrackerCollector

/// Starts the real `nettop`. Run with `LIVE_NETTOP=1`. The download test uses the internet,
/// because `nettop` does not report loopback traffic.
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["LIVE_NETTOP"] == "1"),
  .timeLimit(.minutes(2)))
struct LiveNettopTests {
  /// A collector that reports the PID of the `nettop` it started.
  private final class LiveCollector: Sendable {
    private let storedPID = Mutex<pid_t?>(nil)
    var pid: pid_t? { storedPID.withLock { $0 } }

    func events() -> AsyncStream<CollectorEvent> {
      NettopCollector(
        launch: { [self] onOutput in
          let process = try NettopProcess.launch(onOutput: onOutput)
          storedPID.withLock { $0 = process.pid }
          return process
        }, clock: SuspendingClock()
      ).events()
    }

    /// Fails if collection is interrupted, because the numbers would be wrong.
    func batches() -> AsyncThrowingMapSequence<AsyncStream<CollectorEvent>, SampleBatch> {
      events().map { event in
        guard case .batch(let batch) = event else { throw Interrupted() }
        return batch
      }
    }
  }

  private struct Interrupted: Error {}

  /// A zombie still exists, so this also checks that the process was reaped.
  private static func waitUntilGone(_ pid: pid_t, within limit: Duration) async throws -> Bool {
    let deadline = ContinuousClock.now + limit
    while ContinuousClock.now < deadline {
      if kill(pid, 0) != 0, errno == ESRCH { return true }
      try await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  /// User and system time.
  private static func cpuSeconds(of pid: pid_t) throws -> Double {
    var usage = rusage_info_v2()
    let result = withUnsafeMutablePointer(to: &usage) { pointer in
      pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
      }
    }
    try #require(result == 0)
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    let ticks = Double(usage.ri_user_time + usage.ri_system_time)
    return ticks * Double(timebase.numer) / Double(timebase.denom) / 1e9
  }

  @Test func batchesArriveOncePerSecond() async throws {
    var dates: [Date] = []
    for try await batch in LiveCollector().batches() {
      #expect(batch.startsSession == dates.isEmpty)
      #expect(!batch.samples.isEmpty)
      dates.append(batch.date)
      if dates.count == 11 { break }
    }
    let gaps = zip(dates.dropFirst(), dates).map { $0.timeIntervalSince($1) }
    print("Seconds between batches:", gaps.map { String(format: "%.3f", $0) })
    #expect(gaps.allSatisfy { (0.5...1.5).contains($0) })
    #expect((9.5...10.5).contains(gaps.reduce(0, +)))
  }

  @Test func measuresAShortDownload() async throws {
    let size = 5_000_000
    let curl = Process()
    curl.executableURL = URL(filePath: "/usr/bin/curl")
    curl.arguments = [
      "--silent", "--fail", "--max-time", "60", "--output", "/dev/null",
      "https://speed.cloudflare.com/__down?bytes=\(size)",
    ]
    defer { if curl.isRunning { curl.terminate() } }

    var measured: ByteCount?
    var batchesAfterExit = 0
    for try await batch in LiveCollector().batches() {
      if batch.startsSession {
        try curl.run()
        continue
      }
      if let sample = batch.samples.first(where: { $0.pid == curl.processIdentifier }) {
        #expect(sample.name == "curl")
        measured = sample.counters
      }
      if !curl.isRunning { batchesAfterExit += 1 }
      if batchesAfterExit == 3 { break }
    }

    #expect(curl.terminationStatus == 0)
    let received = try #require(measured).received
    print("Downloaded \(size) bytes, nettop reported \(received)")
    #expect(abs(Double(received) / Double(size) - 1) < 0.05)
  }

  @Test func usesLittleCPU() async throws {
    let collector = LiveCollector()
    var start: (time: ContinuousClock.Instant, cpu: Double)?
    for try await _ in collector.batches() {
      let pid = try #require(collector.pid)
      let now = ContinuousClock.now
      let cpu = try Self.cpuSeconds(of: pid)
      guard let start else {
        start = (now, cpu)
        continue
      }
      let elapsed = (now - start.time) / .seconds(1)
      guard elapsed >= 30 else { continue }
      let share = (cpu - start.cpu) / elapsed
      print(String(format: "nettop used %.3f%% CPU over %.0f s", share * 100, elapsed))
      #expect(share > 0)
      #expect(share < 0.01)
      break
    }
  }

  @Test func cancellingEndsAndReapsNettop() async throws {
    let collector = LiveCollector()
    let (started, continuation) = AsyncStream<Void>.makeStream()
    let events = collector.events()
    let consumer = Task { for await _ in events { continuation.yield() } }
    var iterator = started.makeAsyncIterator()
    _ = await iterator.next()

    let pid = try #require(collector.pid)
    consumer.cancel()
    #expect(try await Self.waitUntilGone(pid, within: .seconds(3)))
  }

  /// The body runs in a separate process, which is stopped for longer than the header limit.
  @Test func aPausedHostKeepsItsSession() async throws {
    await #expect(processExitsWith: .success) {
      let pause = Process()
      pause.executableURL = URL(filePath: "/bin/sh")
      pause.arguments = ["-c", "kill -STOP $PPID; sleep 12; kill -CONT $PPID"]

      var batchCount = 0
      var longestGap: TimeInterval = 0
      var previous: Date?
      // Throws if collection is interrupted.
      for try await batch in LiveCollector().batches() {
        batchCount += 1
        #expect(batch.startsSession == (batchCount == 1))
        if let previous { longestGap = max(longestGap, batch.date.timeIntervalSince(previous)) }
        previous = batch.date
        if batchCount == 2 { try pause.run() }
        if longestGap > 10, !pause.isRunning { break }
      }
      #expect(longestGap > 10)
    }
  }

  /// The body runs in a separate process, which hosts the collector and is killed.
  @Test func nettopEndsWhenItsHostIsKilled() async throws {
    let result = try await #require(
      processExitsWith: .signal(SIGKILL), observing: [\.standardOutputContent]
    ) {
      // As under `nohup`. `nettop` must not inherit this.
      signal(SIGHUP, SIG_IGN)
      let collector = LiveCollector()
      for try await _ in collector.batches() {
        guard let pid = collector.pid else { break }
        print("\nnettop-pid:\(pid)")
        fflush(stdout)
        kill(getpid(), SIGKILL)
      }
    }

    let output = String(decoding: result.standardOutputContent, as: UTF8.self)
    let line = try #require(output.split(separator: "\n").first { $0.hasPrefix("nettop-pid:") })
    let pid = try #require(pid_t(line.dropFirst("nettop-pid:".count)))
    let start = ContinuousClock.now
    let isGone = try await Self.waitUntilGone(pid, within: .seconds(5))
    print("nettop \(pid) gone: \(isGone), after \(ContinuousClock.now - start)")
    #expect(isGone)
    if !isGone { kill(pid, SIGKILL) }
  }
}
