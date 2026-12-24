import Synchronization
import TrackerCore

/// Delivers the events a test sends. Events sent before anyone listens are kept.
public final class FakeCollector: UsageCollecting {
  private struct State {
    var continuation: AsyncStream<CollectorEvent>.Continuation?
    var waiting: [CollectorEvent] = []
    var startCount = 0
    var cancellationCount = 0
  }

  private let state = Mutex(State())

  public init() {}

  /// How often `events()` was called.
  public var startCount: Int { state.withLock { $0.startCount } }

  /// How often a consumer stopped listening before the stream finished.
  public var cancellationCount: Int { state.withLock { $0.cancellationCount } }

  public func events() -> AsyncStream<CollectorEvent> {
    let (stream, continuation) = AsyncStream<CollectorEvent>.makeStream()
    state.withLock { state in
      state.startCount += 1
      let id = state.startCount
      continuation.onTermination = { [weak self] reason in
        guard case .cancelled = reason else { return }
        self?.state.withLock { state in
          state.cancellationCount += 1
          // A late cancellation must not disconnect a newer consumer.
          if state.startCount == id { state.continuation = nil }
        }
      }
      state.continuation = continuation
      for event in state.waiting { continuation.yield(event) }
      state.waiting = []
    }
    return stream
  }

  public func send(_ event: CollectorEvent) {
    state.withLock { state in
      if let continuation = state.continuation {
        continuation.yield(event)
      } else {
        state.waiting.append(event)
      }
    }
  }

  public func send(_ batch: SampleBatch) {
    send(.batch(batch))
  }

  /// Ends the current stream.
  public func finish() {
    // Finish outside the lock: it calls `onTermination`, which takes the lock.
    let continuation = state.withLock { state in
      defer { state.continuation = nil }
      return state.continuation
    }
    continuation?.finish()
  }
}
