import Foundation
import Testing

@testable import TrackerCore

struct UsageCounterTests {
  private var counter = UsageCounter()

  private func id(_ name: String, pid: Int32 = 1) -> UsageCounter.ProcessID {
    UsageCounter.ProcessID(pid: pid, name: name)
  }

  private mutating func count(
    _ seconds: TimeInterval, startsSession: Bool = false, _ samples: ProcessSample...
  ) -> UsageCounter.Result {
    counter.count(
      SampleBatch(
        date: Date(timeIntervalSince1970: 1_800_000_000 + seconds), startsSession: startsSession,
        samples: samples))
  }

  // MARK: - Usage

  @Test mutating func baselineCountsNothing() {
    let result = count(0, startsSession: true, sample("curl", 500, 50))
    #expect(result.isBaseline)
    #expect(result.usage.isEmpty)
    #expect(result.needsIdentity == [id("curl")])
    #expect(counter.speeds.isEmpty)
  }

  @Test mutating func firstBatchIsABaselineEvenWithoutTheFlag() {
    let result = count(0, sample("curl", 500))
    #expect(result.isBaseline)
    #expect(result.usage.isEmpty)
  }

  @Test mutating func laterProcessesCountInFull() {
    _ = count(0, startsSession: true)
    let result = count(1, sample("curl", 500, 50))
    #expect(result.usage == [id("curl"): ByteCount(received: 500, sent: 50)])
    #expect(result.needsIdentity == [id("curl")])
  }

  @Test mutating func knownProcessesCountTheIncrease() {
    _ = count(0, startsSession: true, sample("curl", 500, 50))
    let result = count(1, sample("curl", 700, 51))
    #expect(result.usage == [id("curl"): ByteCount(received: 200, sent: 1)])
    #expect(result.needsIdentity.isEmpty)
    let unchanged = count(2, sample("curl", 700, 51))
    #expect(unchanged.usage.isEmpty)
  }

  @Test mutating func pidAndNameTogetherIdentifyAProcess() {
    _ = count(0, startsSession: true, sample("curl", 500, pid: 1))
    let result = count(1, sample("curl", 10, pid: 2), sample("ssh", 20, pid: 1))
    #expect(
      result.usage == [
        id("curl", pid: 2): ByteCount(received: 10, sent: 0),
        id("ssh", pid: 1): ByteCount(received: 20, sent: 0),
      ])
  }

  @Test mutating func restartedCounterCountsItsNewValue() {
    _ = count(0, startsSession: true, sample("curl", 500, 50))
    let result = count(1, sample("curl", 30, 5))
    #expect(result.usage == [id("curl"): ByteCount(received: 30, sent: 5)])
    #expect(result.needsIdentity == [id("curl")])
  }

  @Test mutating func directionsRestartSeparately() {
    _ = count(0, startsSession: true, sample("curl", 500, 50))
    let result = count(1, sample("curl", 30, 60))
    #expect(result.usage == [id("curl"): ByteCount(received: 30, sent: 10)])
    #expect(result.needsIdentity == [id("curl")])
  }

  @Test mutating func returningProcessContinuesFromItsLastCounter() {
    _ = count(0, startsSession: true, sample("curl", 500))
    _ = count(1)
    _ = count(2)
    let result = count(3, sample("curl", 520))
    #expect(result.usage == [id("curl"): ByteCount(received: 20, sent: 0)])
    #expect(result.needsIdentity.isEmpty)
  }

  @Test mutating func newSessionForgetsAllCounters() {
    _ = count(0, startsSession: true, sample("curl", 500), sample("ssh", 100, pid: 2))
    let baseline = count(1, startsSession: true, sample("curl", 900))
    #expect(baseline.usage.isEmpty)
    let result = count(2, sample("curl", 901), sample("ssh", 105, pid: 2))
    #expect(result.usage[id("curl")] == ByteCount(received: 1, sent: 0))
    #expect(result.usage[id("ssh", pid: 2)] == ByteCount(received: 105, sent: 0))
  }

  // MARK: - Speed

  @Test mutating func speedUsesTheRealInterval() {
    _ = count(0, startsSession: true, sample("curl", 0))
    _ = count(4, sample("curl", 1000, 200))
    #expect(counter.speeds == [id("curl"): ByteRate(received: 250, sent: 50)])
    _ = count(4.5, sample("curl", 1100, 200))
    #expect(counter.speeds == [id("curl"): ByteRate(received: 200, sent: 0)])
    _ = count(5.5, sample("curl", 1100, 200))
    #expect(counter.speeds.isEmpty)
  }

  @Test(arguments: [0, 0.25]) mutating func shortIntervalCarriesItsBytes(gap: TimeInterval) {
    _ = count(0, startsSession: true)
    _ = count(1, sample("curl", 100))
    let result = count(1 + gap, sample("curl", 300))
    #expect(result.usage == [id("curl"): ByteCount(received: 200, sent: 0)])
    #expect(counter.speeds == [id("curl"): ByteRate(received: 100, sent: 0)])
    _ = count(3, sample("curl", 400))
    #expect(counter.speeds == [id("curl"): ByteRate(received: 150, sent: 0)])
  }

  @Test mutating func shortIntervalsAddUp() {
    _ = count(0, startsSession: true)
    _ = count(0.25, sample("curl", 100))
    #expect(counter.speeds.isEmpty)
    _ = count(0.5, sample("curl", 200))
    #expect(counter.speeds == [id("curl"): ByteRate(received: 400, sent: 0)])
  }

  @Test mutating func backwardsDateRestartsTheCalculation() {
    _ = count(0, startsSession: true)
    _ = count(100, sample("curl", 1000))
    let result = count(50, sample("curl", 9000))
    #expect(result.usage == [id("curl"): ByteCount(received: 8000, sent: 0)])
    #expect(counter.speeds == [id("curl"): ByteRate(received: 10, sent: 0)])
    _ = count(52, sample("curl", 9100))
    #expect(counter.speeds == [id("curl"): ByteRate(received: 50, sent: 0)])
  }

  @Test mutating func smallStepBackAfterAShortIntervalAlsoRestarts() {
    _ = count(0, startsSession: true)
    _ = count(0.25, sample("curl", 1000))
    _ = count(0.125, sample("curl", 2000))
    #expect(counter.speeds.isEmpty)
    _ = count(1.125, sample("curl", 2010))
    #expect(counter.speeds == [id("curl"): ByteRate(received: 10, sent: 0)])
  }

  @Test mutating func newSessionHasNoSpeed() {
    _ = count(0, startsSession: true)
    _ = count(1, sample("curl", 100))
    _ = count(2, startsSession: true, sample("curl", 5000))
    #expect(counter.speeds.isEmpty)
    _ = count(3, sample("curl", 5010))
    #expect(counter.speeds == [id("curl"): ByteRate(received: 10, sent: 0)])
  }
}
