import TrackerCore

/// Collects usage from one long-running `nettop` process per stream.
public final class NettopCollector: UsageCollecting {
  private let run: @Sendable (@escaping @Sendable (CollectorEvent) -> Void) async -> Void

  public convenience init() {
    self.init(launch: { try NettopProcess.launch(onOutput: $0) }, clock: SuspendingClock())
  }

  init<C: Clock>(launch: @escaping NettopLauncher, clock: C) where C.Duration == Duration {
    run = { onEvent in
      await NettopSupervisor(launch: launch, clock: clock, onEvent: onEvent).run()
    }
  }

  public func events() -> AsyncStream<CollectorEvent> {
    // Unbounded: losing the first batch of a session would corrupt the counting.
    let (stream, continuation) = AsyncStream<CollectorEvent>.makeStream()
    let task = Task { [run] in
      await run { continuation.yield($0) }
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }
}
