import Foundation
import TrackerCore

/// Sends the snapshots a test provides to every consumer.
public actor FakeTracker: UsageTracking {
  public private(set) var startCount = 0
  public private(set) var stopCount = 0
  /// How often `save()` was called, failures included.
  public private(set) var saveCount = 0
  private var current: TodaySnapshot
  private var consumers: [UUID: AsyncStream<TodaySnapshot>.Continuation] = [:]
  private var nextSaveError: (any Error)?

  /// Starts with `snapshot`, or with an empty one that has the status `.starting`.
  public init(snapshot: TodaySnapshot? = nil) {
    current =
      snapshot
      ?? TodaySnapshot(
        day: Calendar.current.startOfDay(for: Date()), status: .starting, bytes: .zero,
        speed: .zero, apps: [])
  }

  /// How many streams are open.
  public var consumerCount: Int { consumers.count }

  public func send(_ snapshot: TodaySnapshot) {
    current = snapshot
    for consumer in consumers.values { consumer.yield(snapshot) }
  }

  /// Makes the next `save()` fail.
  public func failNextSave(with error: any Error) {
    nextSaveError = error
  }

  public func start() async { startCount += 1 }

  public func stop() async { stopCount += 1 }

  public func save() async throws {
    saveCount += 1
    if let error = nextSaveError {
      nextSaveError = nil
      throw error
    }
  }

  public func snapshots() async -> AsyncStream<TodaySnapshot> {
    let (stream, continuation) = AsyncStream<TodaySnapshot>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    continuation.onTermination = { [weak self] _ in
      Task { await self?.removeConsumer(id) }
    }
    consumers[id] = continuation
    continuation.yield(current)
    return stream
  }

  private func removeConsumer(_ id: UUID) {
    consumers[id] = nil
  }
}
