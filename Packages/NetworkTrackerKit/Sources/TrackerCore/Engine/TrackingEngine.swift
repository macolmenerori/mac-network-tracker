import Foundation

/// Stub: reports `.starting` and tracks nothing. T05 implements it.
public actor TrackingEngine: UsageTracking {
  private let collector: any UsageCollecting
  private let identifier: any ProcessIdentifying
  private let store: any UsageStoring
  private let calendar: @Sendable () -> Calendar
  private let now: @Sendable () -> Date

  public init(
    collector: any UsageCollecting,
    identifier: any ProcessIdentifying,
    store: any UsageStoring,
    calendar: @escaping @Sendable () -> Calendar,
    now: @escaping @Sendable () -> Date
  ) {
    self.collector = collector
    self.identifier = identifier
    self.store = store
    self.calendar = calendar
    self.now = now
  }

  public func start() async {}

  public func stop() async {}

  public func save() async throws {}

  public func snapshots() async -> AsyncStream<TodaySnapshot> {
    let snapshot = TodaySnapshot(
      day: calendar().startOfDay(for: now()), status: .starting, bytes: .zero, speed: .zero,
      apps: [])
    return AsyncStream { continuation in
      continuation.yield(snapshot)
      continuation.finish()
    }
  }
}
