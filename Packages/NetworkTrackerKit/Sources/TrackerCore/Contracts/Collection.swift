import Foundation

/// One nettop row. The counters are cumulative.
public struct ProcessSample: Sendable, Hashable {
  public var pid: Int32
  public var name: String
  public var counters: ByteCount

  public init(pid: Int32, name: String, counters: ByteCount) {
    self.pid = pid
    self.name = name
    self.counters = counters
  }
}

public struct SampleBatch: Sendable, Hashable {
  /// When the batch arrived.
  public var date: Date
  /// True for the first batch after nettop starts or restarts.
  public var startsSession: Bool
  public var samples: [ProcessSample]

  public init(date: Date, startsSession: Bool, samples: [ProcessSample]) {
    self.date = date
    self.startsSession = startsSession
    self.samples = samples
  }
}

public enum CollectorEvent: Sendable, Hashable {
  case batch(SampleBatch)
  /// Collection stopped and will be retried. The message is for the user.
  case interrupted(message: String)
}

public protocol UsageCollecting: Sendable {
  /// Starts collecting. Supports one consumer; cancelling it stops nettop.
  func events() -> AsyncStream<CollectorEvent>
}
