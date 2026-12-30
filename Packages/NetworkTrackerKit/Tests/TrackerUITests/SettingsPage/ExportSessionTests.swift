import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerUI

@MainActor
struct ExportSessionTests {
  private struct TestError: LocalizedError {
    var errorDescription: String? { "The disk is full." }
  }

  private let tracker = FakeTracker()
  private let exporter = FakeExporter()
  private let session = ExportSession()
  private let destination = ExportSession.Destination(
    format: .json, url: URL(filePath: "/nowhere/usage.json"))

  @Test func exportsToTheChosenDestination() async {
    await start()?.value
    #expect(session.state == .finished(destination.url))
    #expect(await exporter.requests == [.init(format: .json, url: destination.url)])
  }

  @Test func savesBeforeExporting() async {
    await exporter.gate.close()
    let export = start()
    await exporter.gate.waitUntilBlocked()
    #expect(await tracker.saveCount == 1)
    #expect(session.state == .exporting)
    await exporter.gate.open()
    await export?.value
  }

  @Test func cancellingThePanelDoesNothing() async {
    let export = session.start(tracker: tracker, exporter: exporter) { nil }
    #expect(session.state == .choosing)
    await export?.value
    #expect(session.state == .idle)
    #expect(await tracker.saveCount == 0)
    #expect(await exporter.requests.isEmpty)
  }

  @Test func aFailedSaveExportsNothing() async {
    await tracker.failNextSave(with: TestError())
    await start()?.value
    #expect(failure?.contains("nothing was exported") == true)
    #expect(failure?.contains("The disk is full.") == true)
    #expect(await exporter.requests.isEmpty)
  }

  @Test func aFailedExportShowsTheErrorAndCanBeRepeated() async {
    await exporter.failNextExport(with: TestError())
    await start()?.value
    #expect(failure?.contains("The disk is full.") == true)
    await start()?.value
    #expect(session.state == .finished(destination.url))
  }

  @Test func refusesASecondExportWhileThePanelIsOpen() async {
    let export = start()
    #expect(session.state == .choosing)
    #expect(start() == nil)
    await export?.value
    #expect(await exporter.requests.count == 1)
  }

  @Test func refusesASecondExportWhileExporting() async {
    await exporter.gate.close()
    let export = start()
    await exporter.gate.waitUntilBlocked()
    #expect(session.isBusy)
    #expect(start() == nil)
    await exporter.gate.open()
    await export?.value
    #expect(await exporter.requests.count == 1)
  }

  @Test func anExportContinuesAfterThePageCloses() async {
    await exporter.gate.close()
    let export = start()
    await exporter.gate.waitUntilBlocked()
    session.pageClosed()
    #expect(session.state == .exporting)
    await exporter.gate.open()
    await export?.value
    #expect(session.state == .finished(destination.url))
  }

  @Test func closingThePageRemovesTheResult() async {
    await start()?.value
    session.pageClosed()
    #expect(session.state == .idle)
  }

  @Test func suggestedNameUsesTheLocalDate() throws {
    // 23:30 on 23 December in UTC is already the next day in Madrid.
    let date = try Date("2026-12-23T23:30:00Z", strategy: .iso8601)
    var calendar = Calendar(identifier: .buddhist)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Madrid"))
    #expect(
      ExportPanel.suggestedName(for: .csv, on: date, in: calendar)
        == "network-usage-2026-12-24.csv")
    calendar.timeZone = .gmt
    #expect(
      ExportPanel.suggestedName(for: .json, on: date, in: calendar)
        == "network-usage-2026-12-23.json")
  }

  @Test(arguments: [
    ("usage.csv", ExportFormat.csv, ExportFormat.csv),
    ("usage.json", .csv, .json),
    ("usage.JSON", .csv, .json),
    ("usage.txt", .json, .json),
  ])
  func theFileNameDecidesTheFormat(name: String, selected: ExportFormat, expected: ExportFormat) {
    let url = URL(filePath: "/nowhere/\(name)")
    #expect(ExportPanel.format(for: url, selected: selected.contentType) == expected)
  }

  private func start() -> Task<Void, Never>? {
    session.start(tracker: tracker, exporter: exporter) { [destination] in destination }
  }

  private var failure: String? {
    guard case .failed(let message) = session.state else { return nil }
    return message
  }
}
