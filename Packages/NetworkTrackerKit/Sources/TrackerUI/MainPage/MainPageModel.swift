import Foundation
import Observation
import TrackerCore

/// What the main page shows, apart from how it looks.
@MainActor @Observable
final class MainPageModel {
  /// A process outside an app has the same key as its group, so the two need different cases.
  enum RowID: Hashable {
    case app(String)
    case process(String)
  }

  /// What the area below the header shows.
  enum Content: Hashable {
    /// Nothing is known yet. Shows nothing, so that opening the page does not flash.
    case blank
    case starting
    case noUsage
    case interruptedWithoutUsage
    case list
  }

  /// The place of an app in the list, without its numbers.
  struct AppEntry: Hashable, Identifiable {
    /// The app's ID.
    var id: String
    /// Empty unless there are several, because only then can the app be expanded.
    var processIDs: [String]
  }

  struct Speed: Hashable {
    /// Nil while nothing is being measured. A zero would claim that nothing uses the network.
    var text: String?
    var isIdle: Bool
  }

  private(set) var snapshot: TodaySnapshot?
  /// The list's order. Changes only when the order does, not with every new number: comparing
  /// 200 rows costs SwiftUI about 50 ms, which would interrupt scrolling every second.
  private(set) var entries: [AppEntry] = []
  private var appsByID: [String: AppUsage] = [:]
  private var processesByID: [String: ProcessUsage] = [:]
  private(set) var expandedApps: Set<String> = []
  var selection: RowID?

  private let tracker: any UsageTracking
  private let settings: AppSettings
  private let locale: Locale

  init(
    tracker: any UsageTracking, settings: AppSettings, locale: Locale = .autoupdatingCurrent
  ) {
    self.tracker = tracker
    self.settings = settings
    self.locale = locale
  }

  /// Follows the tracker until the calling task is cancelled.
  func run() async {
    for await snapshot in await tracker.snapshots() {
      show(snapshot)
    }
  }

  private func show(_ snapshot: TodaySnapshot) {
    self.snapshot = snapshot
    appsByID = Dictionary(snapshot.apps.map { ($0.id, $0) }) { first, _ in first }
    processesByID = Dictionary(
      snapshot.apps.flatMap(\.processes).map { ($0.id, $0) }
    ) { first, _ in first }
    let entries = snapshot.apps.map { app in
      AppEntry(id: app.id, processIDs: app.processes.count > 1 ? app.processes.map(\.id) : [])
    }
    if entries != self.entries { self.entries = entries }
  }

  // MARK: - State

  func app(_ id: String) -> AppUsage? { appsByID[id] }

  func process(_ id: String) -> ProcessUsage? { processesByID[id] }

  var content: Content {
    guard let snapshot else { return .blank }
    guard snapshot.apps.isEmpty else { return .list }
    return switch snapshot.status {
    case .starting: .starting
    case .running: .noUsage
    case .interrupted: .interruptedWithoutUsage
    }
  }

  var interruption: String? {
    guard case .interrupted(let message) = snapshot?.status else { return nil }
    return message
  }

  /// With an empty list, the list area already shows that the app is starting.
  var showsHeaderSpinner: Bool {
    snapshot?.status == .starting && content == .list
  }

  // MARK: - Text

  func amount(_ bytes: Int64) -> String {
    UsageFormatter.amount(bytes, unit: settings.amountUnit, locale: locale)
  }

  func speed(_ bytesPerSecond: Double) -> Speed {
    guard snapshot?.status == .running else { return Speed(text: nil, isIdle: true) }
    return Speed(
      text: UsageFormatter.speed(bytesPerSecond, unit: settings.speedUnit, locale: locale),
      isIdle: bytesPerSecond <= 0)
  }

  // MARK: - Expanding

  func isExpanded(_ appID: String) -> Bool {
    expandedApps.contains(appID)
  }

  func setExpanded(_ isExpanded: Bool, _ appID: String) {
    if isExpanded, let app = app(appID), app.processes.count > 1 {
      expandedApps.insert(appID)
    } else {
      expandedApps.remove(appID)
    }
  }

  /// Does nothing for rows that cannot be expanded.
  func toggle(_ row: RowID) {
    guard case .app(let id) = row else { return }
    setExpanded(!isExpanded(id), id)
  }
}
