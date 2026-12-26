/// Decides how long to wait before starting `nettop` again.
struct RestartBackoff {
  static let maximumDelay: Duration = .seconds(60)
  /// Output for this long means that the last restart worked.
  static let healthyPeriod: Duration = .seconds(60)

  private var upcomingDelay: Duration = .seconds(1)

  /// - Parameter healthyOutput: how long the session that just ended delivered output.
  mutating func nextDelay(afterHealthyOutput healthyOutput: Duration) -> Duration {
    if healthyOutput >= Self.healthyPeriod { upcomingDelay = .seconds(1) }
    let delay = upcomingDelay
    upcomingDelay = min(delay * 2, Self.maximumDelay)
    return delay
  }
}
