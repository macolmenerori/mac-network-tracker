import Foundation
import os

/// Connects the collector, the identities and the store, and publishes today's usage.
///
/// The arithmetic is in `UsageCounter` and `UsageLedger`. This type decides when things happen.
public actor TrackingEngine: UsageTracking {
  private static let saveInterval: TimeInterval = 60

  private let collector: any UsageCollecting
  private let identifier: any ProcessIdentifying
  private let store: any UsageStoring
  private let calendar: @Sendable () -> Calendar
  private let now: @Sendable () -> Date
  private let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "Engine")

  private var counter = UsageCounter()
  private var ledger: UsageLedger
  /// Identities of the current `nettop` session.
  private var identities: [UsageCounter.ProcessID: ProcessIdentity] = [:]

  private var status = TrackingStatus.starting
  /// By identity key.
  private var speeds: [String: ByteRate] = [:]
  private var consumers: [UUID: AsyncStream<TodaySnapshot>.Continuation] = [:]

  private var isStarted = false
  /// Tells a `start()` that is still loading whether it was replaced by a newer one.
  private var startCount = 0
  private var reader: Task<Void, Never>?

  /// Saves and loads run one at a time, so that a load never misses or repeats a save.
  private var storeOperation: Task<Void, any Error>?
  private var isSaveDue = false
  private var lastSaveDate: Date?
  private var lastHourStart: Date?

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
    ledger = UsageLedger(day: calendar().interval(ofDayContaining: now()))
  }

  // MARK: - Starting and stopping

  public func start() async {
    guard !isStarted else { return }
    isStarted = true
    startCount += 1
    let thisStart = startCount

    // After a quick stop and start, the previous reader may still be handling its last batch.
    await reader?.value
    ledger.setDay(calendar().interval(ofDayContaining: now()))
    // Loads today's usage. Failures are logged there and retried with the next save.
    try? await save()

    guard isStarted, startCount == thisStart else { return }
    let events = collector.events()
    reader = Task {
      for await event in events { await handle(event) }
      if !Task.isCancelled {
        interrupt(message: "Network usage is no longer being measured.")
      }
    }
  }

  public func stop() async {
    isStarted = false
    reader?.cancel()
    await reader?.value
    if !isStarted {
      status = .starting
      speeds = [:]
      publish()
    }
    // Failures are logged there. The usage stays pending in case tracking starts again.
    try? await save()
  }

  // MARK: - Events

  private func handle(_ event: CollectorEvent) async {
    switch event {
    case .batch(let batch): await handle(batch)
    case .interrupted(let message): interrupt(message: message)
    }
  }

  private func handle(_ batch: SampleBatch) async {
    let result = counter.count(batch)
    if result.isBaseline { identities = [:] }
    for process in result.needsIdentity {
      identities[process] = await identifier.identity(pid: process.pid, nettopName: process.name)
    }

    // Nothing below suspends, so consumers and saves never see half a batch.
    let calendar = calendar()
    let hourStart = calendar.interval(ofHourContaining: batch.date).start
    let previousDay = ledger.day
    ledger.setDay(calendar.interval(ofDayContaining: batch.date))
    for (process, bytes) in result.usage {
      guard let identity = identities[process] else { continue }
      ledger.add(bytes, of: identity, hourStart: hourStart)
    }

    speeds = [:]
    for (process, speed) in counter.speeds {
      guard let key = identities[process]?.key else { continue }
      let other = speeds[key] ?? .zero
      speeds[key] = ByteRate(
        received: other.received + speed.received, sent: other.sent + speed.sent)
    }
    status = .running
    publish()

    scheduleSave(
      at: batch.date, hourStart: hourStart, dayChanged: ledger.day != previousDay)
  }

  private func interrupt(message: String) {
    // The event has no date, and midnight can pass while nothing is collected.
    ledger.setDay(calendar().interval(ofDayContaining: now()))
    status = .interrupted(message: message)
    speeds = [:]
    publish()
    isSaveDue = true
    startSaveIfDue()
  }

  // MARK: - Saving

  public func save() async throws {
    while let storeOperation { _ = await storeOperation.result }
    try await beginStoreOperation()?.value
  }

  /// Uses the dates of the batches instead of a timer, so nothing runs while nothing is measured.
  private func scheduleSave(at date: Date, hourStart: Date, dayChanged: Bool) {
    let hourChanged = lastHourStart.map { $0 != hourStart } ?? false
    lastHourStart = hourStart
    // A clock that was set back would otherwise delay the next save.
    let last = lastSaveDate.map { min($0, date) } ?? date
    lastSaveDate = last
    if dayChanged || hourChanged || date.timeIntervalSince(last) >= Self.saveInterval {
      lastSaveDate = date
      isSaveDue = true
    }
    startSaveIfDue()
  }

  /// Does not wait. If the store is busy, the save starts when the running operation ends.
  private func startSaveIfDue() {
    guard isSaveDue, storeOperation == nil else { return }
    isSaveDue = false
    _ = beginStoreOperation()
  }

  /// Saves pending usage, then loads today's usage if needed. Returns nil if there is nothing to
  /// do. The caller must check that no other operation is running.
  private func beginStoreOperation() -> Task<Void, any Error>? {
    let usage = ledger.beginSave()
    guard !usage.isEmpty || ledger.needsLoad else { return nil }
    // A task of its own: a caller that is cancelled must not stop the save halfway.
    let operation = Task {
      defer {
        storeOperation = nil
        startSaveIfDue()
      }
      try await runStoreOperation(saving: usage)
    }
    storeOperation = operation
    return operation
  }

  private func runStoreOperation(saving usage: [HourlyUsage]) async throws {
    var saveError: (any Error)?
    if !usage.isEmpty {
      do {
        try await store.add(usage)
        ledger.finishSave(succeeded: true)
      } catch {
        ledger.finishSave(succeeded: false)
        saveError = error
        logger.error("Could not save usage: \(error)")
      }
    }

    if ledger.needsLoad {
      let day = ledger.day
      do {
        let saved = try await store.usage(in: day)
        if ledger.finishLoad(saved, of: day) { publish() }
      } catch {
        logger.error("Could not load today's usage: \(error)")
      }
    }
    if let saveError { throw saveError }
  }

  // MARK: - Snapshots

  public func snapshots() async -> AsyncStream<TodaySnapshot> {
    let (stream, continuation) = AsyncStream<TodaySnapshot>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    continuation.onTermination = { [weak self] _ in
      Task { await self?.removeConsumer(id) }
    }
    consumers[id] = continuation
    continuation.yield(currentSnapshot())
    return stream
  }

  private func removeConsumer(_ id: UUID) {
    consumers[id] = nil
  }

  private func publish() {
    guard !consumers.isEmpty else { return }
    let snapshot = currentSnapshot()
    for consumer in consumers.values { consumer.yield(snapshot) }
  }

  private func currentSnapshot() -> TodaySnapshot {
    SnapshotBuilder.snapshot(
      day: ledger.day.start, status: status, usage: ledger.today, speeds: speeds)
  }
}

extension Calendar {
  func interval(ofDayContaining date: Date) -> DateInterval {
    interval(of: .day, containing: date, fallbackLength: 86_400)
  }

  /// The repeated hour at the end of daylight saving time gives two different hours.
  func interval(ofHourContaining date: Date) -> DateInterval {
    interval(of: .hour, containing: date, fallbackLength: 3600)
  }

  private func interval(
    of component: Component, containing date: Date, fallbackLength: TimeInterval
  ) -> DateInterval {
    // Only nil for dates far outside of what a clock can show.
    if let interval = dateInterval(of: component, for: date) { return interval }
    let start = (date.timeIntervalSince1970 / fallbackLength).rounded(.down) * fallbackLength
    return DateInterval(start: Date(timeIntervalSince1970: start), duration: fallbackLength)
  }
}
