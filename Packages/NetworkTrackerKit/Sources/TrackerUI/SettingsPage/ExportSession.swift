import Foundation
import Observation
import TrackerCore
import os

/// The export of all metrics. There is one for the whole app, not one per page, so that an
/// export continues when the page closes, and a new page cannot start a second one.
@MainActor @Observable
final class ExportSession {
  struct Destination: Sendable, Hashable {
    var format: ExportFormat
    var url: URL
  }

  enum State: Sendable, Hashable {
    case idle
    /// The save panel is open.
    case choosing
    case exporting
    case finished(URL)
    case failed(message: String)
  }

  static let shared = ExportSession()

  private(set) var state: State

  @ObservationIgnored private let logger = Logger(
    subsystem: "io.github.macolmenerori.NetworkTracker", category: "Export")

  init(state: State = .idle) {
    self.state = state
  }

  var isBusy: Bool {
    switch state {
    case .choosing, .exporting: true
    case .idle, .finished, .failed: false
    }
  }

  /// Does nothing and returns nil during another export. `chooseDestination` returns nil if the
  /// user cancels.
  @discardableResult
  func start(
    tracker: any UsageTracking, exporter: any UsageExporting,
    chooseDestination: @escaping @MainActor () async -> Destination?
  ) -> Task<Void, Never>? {
    guard !isBusy else { return nil }
    state = .choosing
    return Task {
      guard let destination = await chooseDestination() else {
        state = .idle
        return
      }
      state = .exporting
      state = await export(to: destination, tracker: tracker, exporter: exporter)
    }
  }

  /// Removes a result that the user has seen. A running export continues, and its result waits
  /// for the next visit.
  func pageClosed() {
    if !isBusy { state = .idle }
  }

  private func export(
    to destination: Destination, tracker: any UsageTracking, exporter: any UsageExporting
  ) async -> State {
    do {
      try await tracker.save()
    } catch {
      logger.error("Saving before the export failed: \(error)")
      return .failed(
        message: "Could not save the latest usage, so nothing was exported. "
          + error.localizedDescription)
    }
    do {
      try await exporter.export(destination.format, to: destination.url)
      return .finished(destination.url)
    } catch {
      logger.error("Export failed: \(error)")
      return .failed(message: "Could not export. \(error.localizedDescription)")
    }
  }
}
