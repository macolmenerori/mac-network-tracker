import Testing

@testable import TrackerCollector

struct RestartBackoffTests {
  @Test func delaysDoubleUpToOneMinute() {
    var backoff = RestartBackoff()
    let delays = (0..<8).map { _ in backoff.nextDelay(afterHealthyOutput: .seconds(59)) }
    #expect(delays == [1, 2, 4, 8, 16, 32, 60, 60].map { .seconds($0) })
  }

  @Test func oneMinuteOfOutputResetsTheDelay() {
    var backoff = RestartBackoff()
    for _ in 0..<4 { _ = backoff.nextDelay(afterHealthyOutput: .zero) }
    #expect(backoff.nextDelay(afterHealthyOutput: .seconds(60)) == .seconds(1))
    #expect(backoff.nextDelay(afterHealthyOutput: .zero) == .seconds(2))
  }
}
