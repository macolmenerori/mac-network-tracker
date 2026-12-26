import Foundation
import TrackerCore
import os

typealias NettopLauncher =
  @Sendable (_ onOutput: @escaping @Sendable (NettopOutput) -> Void) throws -> any NettopSession

/// Keeps `nettop` running until its task is cancelled, and reports what it measures.
///
/// `clock` must pause while the Mac sleeps. Otherwise waking up would look like silence.
struct NettopSupervisor<C: Clock>: Sendable where C.Duration == Duration {
  static var silenceBeforeFinishing: Duration { .milliseconds(100) }
  /// A session fails 10 s after its last header, in two steps. If the app itself was stopped,
  /// the first step is overdue when it resumes, although `nettop` is healthy. The second step
  /// leaves time to read the output that is already waiting.
  static var headerLimit: Duration { .seconds(9) }
  static var headerGracePeriod: Duration { .seconds(1) }
  static var interruptionMessage: String {
    "Network usage is temporarily unavailable. Retrying…"
  }

  let launch: NettopLauncher
  let clock: C
  let onEvent: @Sendable (CollectorEvent) -> Void

  private let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "Collector")

  init(
    launch: @escaping NettopLauncher, clock: C,
    onEvent: @escaping @Sendable (CollectorEvent) -> Void
  ) {
    self.launch = launch
    self.clock = clock
    self.onEvent = onEvent
  }

  func run() async {
    var backoff = RestartBackoff()
    while !Task.isCancelled {
      let healthyOutput = await runSession()
      guard !Task.isCancelled else { return }
      let delay = backoff.nextDelay(afterHealthyOutput: healthyOutput)
      logger.notice("Restarting nettop in \(delay.components.seconds) s")
      try? await clock.sleep(until: clock.now.advanced(by: delay), tolerance: nil)
    }
  }

  /// Output and timers share one stream, so they are handled one at a time.
  private enum Signal: Sendable {
    case output(NettopOutput)
    /// Timers carry a number, because one can fire just before it is cancelled.
    case outputPaused(timer: Int)
    case headerLate(timer: Int)
    case headerMissing(timer: Int)
  }

  /// Returns how long the session delivered output.
  private func runSession() async -> Duration {
    let (signals, continuation) = AsyncStream<Signal>.makeStream()
    var parser = NettopParser()
    var firstHeader: C.Instant?
    var lastHeader: C.Instant?

    var timerCount = 0
    var pauseTimer: (number: Int, task: Task<Void, Never>)?
    var headerTimer: (number: Int, task: Task<Void, Never>)?
    defer {
      pauseTimer?.task.cancel()
      headerTimer?.task.cancel()
    }
    func startTimer(
      _ duration: Duration, signal: @escaping @Sendable (Int) -> Signal
    ) -> (number: Int, task: Task<Void, Never>) {
      timerCount += 1
      let number = timerCount
      let deadline = clock.now.advanced(by: duration)
      let task = Task { [clock] in
        do { try await clock.sleep(until: deadline, tolerance: nil) } catch { return }
        continuation.yield(signal(number))
      }
      return (number, task)
    }

    let session: any NettopSession
    do {
      session = try launch { continuation.yield(.output($0)) }
    } catch {
      interrupt(cause: "could not start: \(error)")
      return .zero
    }
    headerTimer = startTimer(Self.headerLimit) { .headerLate(timer: $0) }

    var failure: String?
    // Ends without a failure when the task is cancelled.
    signalLoop: for await signal in signals {
      switch signal {
      case .output(.bytes(let bytes, let date)):
        let (headers, skippedRows) = (parser.headerCount, parser.skippedRowCount)
        for batch in parser.consume(bytes, at: date) { onEvent(.batch(batch)) }

        if skippedRows == 0, parser.skippedRowCount > 0 {
          logger.error("nettop sent rows that could not be read")
        }
        if parser.headerCount > headers {
          lastHeader = clock.now
          firstHeader = firstHeader ?? lastHeader
          headerTimer?.task.cancel()
          headerTimer = startTimer(Self.headerLimit) { .headerLate(timer: $0) }
        }
        pauseTimer?.task.cancel()
        pauseTimer =
          parser.canFinishAfterSilence
          ? startTimer(Self.silenceBeforeFinishing) { .outputPaused(timer: $0) } : nil

      case .outputPaused(let timer):
        guard timer == pauseTimer?.number else { continue }
        if let batch = parser.finishAfterSilence() { onEvent(.batch(batch)) }

      case .headerLate(let timer):
        guard timer == headerTimer?.number else { continue }
        headerTimer = startTimer(Self.headerGracePeriod) { .headerMissing(timer: $0) }

      case .headerMissing(let timer):
        guard timer == headerTimer?.number else { continue }
        failure = "no output"
        break signalLoop

      case .output(.exited(let reason)):
        // Rows that were already read are correct, and the next session is a new baseline.
        if let batch = parser.finishAfterSilence() { onEvent(.batch(batch)) }
        failure = reason
        break signalLoop
      }
    }

    if parser.skippedRowCount > 0 {
      logger.error("Skipped \(parser.skippedRowCount) unreadable nettop rows in this session")
    }
    if let failure, !Task.isCancelled { interrupt(cause: failure) }
    await session.stop()

    guard let firstHeader, let lastHeader else { return .zero }
    return firstHeader.duration(to: lastHeader)
  }

  private func interrupt(cause: String) {
    logger.error("nettop interrupted: \(cause, privacy: .public)")
    onEvent(.interrupted(message: Self.interruptionMessage))
  }
}
