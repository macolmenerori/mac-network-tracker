import Testing
import TrackerCore

@testable import TrackerCollector

extension LiveNettopTests {
  /// Prints the identity of every process that `nettop` currently shows.
  @Test func identifiesEveryProcess() async throws {
    var batch: SampleBatch?
    for await case .batch(let first) in NettopCollector().events() {
      batch = first
      break
    }
    let samples = try #require(batch).samples
    #expect(!samples.isEmpty)

    let resolver = ProcessIdentityResolver()
    for sample in samples {
      let identity = await resolver.identity(pid: sample.pid, nettopName: sample.name)
      print("identity: \(sample.name) -> \(identity.groupName) [\(identity.key)]")
      #expect(!identity.processName.isEmpty)
      #expect(!identity.groupName.isEmpty)
    }
  }
}
