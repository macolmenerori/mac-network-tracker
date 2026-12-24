import TrackerCore

/// Stub: collects nothing. T02 implements it.
public final class NettopCollector: UsageCollecting {
  public init() {}

  public func events() -> AsyncStream<CollectorEvent> {
    AsyncStream { $0.finish() }
  }
}
