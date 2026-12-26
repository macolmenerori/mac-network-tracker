import Foundation

/// Turns the cumulative counters of `nettop` into usage and speeds.
struct UsageCounter {
  struct ProcessID: Hashable, Sendable {
    var pid: Int32
    var name: String
  }

  struct Result: Equatable {
    /// True if the batch only set the starting point, so nothing was counted.
    var isBaseline = false
    /// Bytes counted in this batch. Processes without new usage are left out.
    var usage: [ProcessID: ByteCount] = [:]
    /// New processes, and those whose counters restarted: the PID may belong to another program.
    var needsIdentity: [ProcessID] = []
  }

  /// Dividing by less time than this would turn a few bytes into a huge speed.
  static let shortestSpeedInterval: TimeInterval = 0.5

  /// The latest speeds. Idle processes are left out.
  private(set) var speeds: [ProcessID: ByteRate] = [:]

  /// Kept until the session ends, also for processes that left the stream: one that returns must
  /// not be counted from zero again.
  private var counters: [ProcessID: ByteCount] = [:]
  private var previousDate: Date?
  /// Bytes counted since `speedStart` that are not part of a speed yet.
  private var speedBytes: [ProcessID: ByteCount] = [:]
  private var speedStart = Date.distantPast

  mutating func count(_ batch: SampleBatch) -> Result {
    // Without a starting point, the counters include usage from before the app was opened.
    let isBaseline = batch.startsSession || previousDate == nil
    if isBaseline {
      counters = [:]
      restartSpeeds(at: batch.date)
      speeds = [:]
    }

    var result = Result(isBaseline: isBaseline)
    for sample in batch.samples {
      let process = ProcessID(pid: sample.pid, name: sample.name)
      let (new, previous) = (
        sample.counters, counters.updateValue(sample.counters, forKey: process)
      )
      let didRestart =
        previous.map { new.received < $0.received || new.sent < $0.sent } ?? true
      if didRestart { result.needsIdentity.append(process) }
      guard !isBaseline else { continue }

      let previousBytes = previous ?? .zero
      let bytes = ByteCount(
        received: Self.increase(from: previousBytes.received, to: new.received),
        sent: Self.increase(from: previousBytes.sent, to: new.sent))
      if bytes != .zero { result.usage[process, default: .zero] += bytes }
    }

    if !isBaseline { updateSpeeds(adding: result.usage, at: batch.date) }
    previousDate = batch.date
    return result
  }

  private static func increase(from previous: Int64, to new: Int64) -> Int64 {
    new < previous ? new : new - previous
  }

  private mutating func updateSpeeds(adding usage: [ProcessID: ByteCount], at date: Date) {
    if let previousDate, date < previousDate {
      // The time these bytes took is unknown.
      restartSpeeds(at: date)
      return
    }
    speedBytes.merge(usage, uniquingKeysWith: +)
    let elapsed = date.timeIntervalSince(speedStart)
    guard elapsed >= Self.shortestSpeedInterval else { return }
    speeds = speedBytes.mapValues {
      ByteRate(received: Double($0.received) / elapsed, sent: Double($0.sent) / elapsed)
    }
    restartSpeeds(at: date)
  }

  private mutating func restartSpeeds(at date: Date) {
    speedBytes = [:]
    speedStart = date
  }
}
