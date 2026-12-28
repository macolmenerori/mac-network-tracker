import Foundation
import Observation
import Synchronization
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerUI

@MainActor
struct MainPageModelTests {
  private let tracker = FakeTracker()
  private let settings: AppSettings
  private let model: MainPageModel
  private let temporary: TemporaryDefaults

  init() throws {
    temporary = try TemporaryDefaults()
    settings = AppSettings(defaults: temporary.defaults)
    model = MainPageModel(
      tracker: tracker, settings: settings, locale: Locale(identifier: "en_US"))
  }

  // MARK: - States

  @Test func showsNothingBeforeTheFirstSnapshot() {
    #expect(model.content == .blank)
    #expect(model.interruption == nil)
    #expect(!model.showsHeaderSpinner)
    #expect(model.speed(0).text == nil)
  }

  @Test func startingWithoutUsage() async throws {
    try await show(snapshot(.starting))
    #expect(model.content == .starting)
    #expect(!model.showsHeaderSpinner)
  }

  @Test func startingWithSavedUsage() async throws {
    try await show(snapshot(.starting, [app("a", 1)]))
    #expect(model.content == .list)
    #expect(model.showsHeaderSpinner)
    #expect(model.speed(0).text == nil)
  }

  @Test func runningWithoutUsage() async throws {
    try await show(snapshot(.running))
    #expect(model.content == .noUsage)
    #expect(model.interruption == nil)
  }

  @Test func runningWithUsage() async throws {
    try await show(snapshot(.running, [app("a", 1)]))
    #expect(model.content == .list)
    #expect(!model.showsHeaderSpinner)
  }

  @Test func interruptedKeepsTheTotals() async throws {
    try await show(snapshot(.interrupted(message: "Retrying"), [app("a", 5_000_000)]))
    #expect(model.content == .list)
    #expect(model.interruption == "Retrying")
    #expect(model.snapshot?.bytes.total == 5_000_000)
    #expect(model.speed(0).text == nil)
  }

  @Test func interruptedWithoutUsage() async throws {
    try await show(snapshot(.interrupted(message: "Retrying")))
    #expect(model.content == .interruptedWithoutUsage)
    #expect(model.interruption == "Retrying")
  }

  // MARK: - Text

  @Test func unitChangesApplyAtOnce() async throws {
    try await show(snapshot(.running))
    #expect(model.amount(1_500_000_000) == "1.50 GB")
    #expect(model.speed(2_000_000).text == "2.0 MB/s")

    settings.amountUnit = .megabytes
    settings.speedUnit = .megabitsPerSecond
    #expect(model.amount(1_500_000_000) == "1,500.0 MB")
    #expect(model.speed(2_000_000).text == "16.0 Mbps")
  }

  @Test func onlyAMeasuredZeroIsShownAsIdle() async throws {
    try await show(snapshot(.running))
    #expect(model.speed(0) == .init(text: "0.0 MB/s", isIdle: true))
    #expect(model.speed(1).isIdle == false)
  }

  // MARK: - Expanding

  @Test func expandedRowsSurviveNewTotalsAndANewOrder() async throws {
    let first = app("a", 30, processes: 2)
    try await show(snapshot(.running, [first, app("b", 20, processes: 2)]))
    model.toggle(.app("a"))
    #expect(model.isExpanded("a"))

    let moved = app("a", 40, processes: 3)
    let other = app("b", 90, processes: 2)
    try await show(snapshot(.running, [other, moved]))
    #expect(model.entries.map(\.id) == ["b", "a"])
    #expect(model.isExpanded("a"))
    #expect(!model.isExpanded("b"))

    model.toggle(.app("a"))
    #expect(!model.isExpanded("a"))
  }

  @Test func rowsWithoutSeveralProcessesDoNotExpand() async throws {
    try await show(snapshot(.running, [app("a", 1), app("b", 1, processes: 2)]))
    model.toggle(.app("a"))
    model.toggle(.process("b|0"))
    model.toggle(.app("unknown"))
    #expect(model.expandedApps.isEmpty)
  }

  @Test func entriesListProcessesOnlyWhenThereAreSeveral() async throws {
    try await show(snapshot(.running, [app("a", 2, processes: 2), app("b", 1)]))
    #expect(
      model.entries == [
        .init(id: "a", processIDs: ["a|0", "a|1"]), .init(id: "b", processIDs: []),
      ])
    #expect(model.app("b")?.bytes.total == 1)
    #expect(model.process("a|0")?.bytes.total == 2)
  }

  @Test func newNumbersInTheSameOrderDoNotChangeTheEntries() async throws {
    try await show(snapshot(.running, [app("a", 2), app("b", 1)]))
    let didChange = Mutex(false)
    withObservationTracking {
      _ = model.entries
    } onChange: {
      didChange.withLock { $0 = true }
    }

    try await show(snapshot(.running, [app("a", 9), app("b", 1)]))
    #expect(model.app("a")?.bytes.total == 9)
    #expect(!didChange.withLock { $0 })

    try await show(snapshot(.running, [app("b", 10), app("a", 9)]))
    #expect(didChange.withLock { $0 })
  }

  // MARK: - Subscription

  @Test func closingThePageEndsTheSubscription() async throws {
    let page = Task { await model.run() }
    try await wait { await tracker.consumerCount == 1 }
    page.cancel()
    await page.value
    try await wait { await tracker.consumerCount == 0 }

    let last = model.snapshot
    await tracker.send(snapshot(.running, [app("late", 1)]))
    #expect(model.snapshot == last)
  }

  // MARK: - Helpers

  /// Opens the page, waits until it shows the snapshot, and closes it.
  private func show(_ snapshot: TodaySnapshot) async throws {
    await tracker.send(snapshot)
    let page = Task { await model.run() }
    defer { page.cancel() }
    try await wait { model.snapshot == snapshot }
  }

  private func wait(until condition: () async -> Bool) async throws {
    for _ in 0..<2_000 {
      if await condition() { return }
      try await Task.sleep(for: .milliseconds(1))
    }
    Issue.record("The condition was not met in time.")
  }

  private func snapshot(_ status: TrackingStatus, _ apps: [AppUsage] = []) -> TodaySnapshot {
    TodaySnapshot(
      day: Date(timeIntervalSince1970: 0), status: status,
      bytes: apps.reduce(.zero) { $0 + $1.bytes }, speed: .zero, apps: apps)
  }

  private func app(_ id: String, _ received: Int64, processes count: Int = 1) -> AppUsage {
    AppUsage(
      id: id, name: id, appPath: nil, bytes: ByteCount(received: received, sent: 0),
      speed: .zero,
      processes: (0..<count).map { index in
        ProcessUsage(
          process: ProcessIdentity(
            key: "\(id)|\(index)", processName: "\(id) \(index)", executablePath: nil, app: nil),
          bytes: index == 0 ? ByteCount(received: received, sent: 0) : .zero, speed: .zero)
      })
  }
}
