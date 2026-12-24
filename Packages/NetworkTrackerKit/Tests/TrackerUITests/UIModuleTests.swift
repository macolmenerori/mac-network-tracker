import Foundation
import Testing
import TrackerCore

@testable import TrackerUI

@MainActor
struct UIModuleTests {
  @Test func navigationStartsOnTheMainPage() {
    #expect(AppNavigation().page == .main)
  }

  @Test func settingsHaveTheDocumentedDefaults() throws {
    let suite = "UIModuleTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let settings = AppSettings(defaults: defaults)
    #expect(settings.amountUnit == .automatic)
    #expect(settings.speedUnit == .megabytesPerSecond)
    #expect(settings.theme == .automatic)
    #expect(settings.showsLiveSpeed == false)
  }

  @Test func sampleSnapshotsFollowTheContract() {
    for snapshot in [TodaySnapshot.sample, .sampleEmpty, .sampleInterrupted] {
      #expect(snapshot.bytes == snapshot.apps.reduce(.zero) { $0 + $1.bytes })
      let appTotals = snapshot.apps.map(\.bytes.total)
      #expect(appTotals == appTotals.sorted(by: >))
      for app in snapshot.apps {
        #expect(app.bytes == app.processes.reduce(.zero) { $0 + $1.bytes })
        #expect(app.processes.allSatisfy { $0.process.groupKey == app.id })
        let totals = app.processes.map(\.bytes.total)
        #expect(totals == totals.sorted(by: >))
      }
    }
  }

  @Test func previewDependenciesDeliverTheSnapshot() async {
    let dependencies = AppDependencies.preview(
      snapshot: .sampleInterrupted, loginStatus: .requiresApproval)
    var snapshots = await dependencies.tracker.snapshots().makeAsyncIterator()
    #expect(await snapshots.next() == .sampleInterrupted)
    #expect(dependencies.loginItem.status == .requiresApproval)
  }
}
