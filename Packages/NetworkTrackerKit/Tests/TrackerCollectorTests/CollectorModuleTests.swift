import Testing
import TrackerCollector

struct CollectorModuleTests {
  /// PID -1 never exists, so this stays true once lookups are implemented.
  @Test func unknownProcessFallsBackToTheNettopName() async {
    let identity = await ProcessIdentityResolver().identity(pid: -1, nettopName: "Some Helper")
    #expect(identity.key == "name:Some Helper")
    #expect(identity.processName == "Some Helper")
    #expect(identity.app == nil)
  }
}
