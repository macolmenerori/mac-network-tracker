import Foundation

enum SnapshotBuilder {
  /// `speeds` are by identity key.
  static func snapshot(
    day: Date, status: TrackingStatus, usage: [(process: ProcessIdentity, bytes: ByteCount)],
    speeds: [String: ByteRate]
  ) -> TodaySnapshot {
    let processes = usage.filter { $0.bytes != .zero }.map {
      ProcessUsage(process: $0.process, bytes: $0.bytes, speed: speeds[$0.process.key] ?? .zero)
    }
    let apps = Dictionary(grouping: processes, by: \.process.groupKey)
      .compactMap { app(id: $0, processes: $1) }
      .sorted { isOrdered(($0.bytes, $0.name, $0.id), ($1.bytes, $1.name, $1.id)) }
    return TodaySnapshot(
      day: day, status: status, bytes: sum(apps.map(\.bytes)), speed: sum(apps.map(\.speed)),
      apps: apps)
  }

  private static func app(id: String, processes: [ProcessUsage]) -> AppUsage? {
    let sorted = processes.sorted {
      isOrdered(
        ($0.bytes, $0.process.processName, $0.id), ($1.bytes, $1.process.processName, $1.id))
    }
    guard let main = sorted.first?.process else { return nil }
    return AppUsage(
      id: id, name: main.groupName, appPath: main.app?.path, bytes: sum(sorted.map(\.bytes)),
      speed: sum(sorted.map(\.speed)), processes: sorted)
  }

  private typealias SortValues = (bytes: ByteCount, name: String, id: String)

  /// Ends with the ID, so that equal rows do not swap places between snapshots.
  private static func isOrdered(_ lhs: SortValues, _ rhs: SortValues) -> Bool {
    (rhs.bytes.total, lhs.name, lhs.id) < (lhs.bytes.total, rhs.name, rhs.id)
  }

  private static func sum(_ values: [ByteCount]) -> ByteCount { values.reduce(.zero, +) }

  private static func sum(_ values: [ByteRate]) -> ByteRate {
    ByteRate(
      received: values.reduce(0) { $0 + $1.received }, sent: values.reduce(0) { $0 + $1.sent })
  }
}
