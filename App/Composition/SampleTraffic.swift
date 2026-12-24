import Foundation
import TrackerCore
import TrackerTestSupport

/// Made-up traffic, so that the pages can be tried before the collector exists. T12 deletes it.
struct SampleTraffic {
  private struct Source {
    var process: ProcessIdentity
    var bytes: ByteCount
    /// The highest speeds, in bytes per second.
    var peak: ByteCount
  }

  private var sources: [Source]

  /// Sends a new snapshot every second until the task is cancelled.
  static func run(on tracker: FakeTracker) async {
    var traffic = SampleTraffic()
    while !Task.isCancelled {
      await tracker.send(traffic.nextSecond())
      do {
        try await Task.sleep(for: .seconds(1))
      } catch {
        return
      }
    }
  }

  private init() {
    let safari = AppIdentity(
      bundleID: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app")
    let mail = AppIdentity(
      bundleID: "com.apple.mail", name: "Mail", path: "/System/Applications/Mail.app")
    let music = AppIdentity(
      bundleID: "com.apple.Music", name: "Music", path: "/System/Applications/Music.app")

    sources = [
      Self.source("Safari Networking", in: safari, start: 420_000_000, 18_000_000, 9_000_000),
      Self.source("Safari", in: safari, start: 6_000_000, 900_000, 40_000),
      Self.source("Music", in: music, start: 415_000_000, 2_000_000, 12_000_000),
      Self.source("Mail", in: mail, start: 38_000_000, 7_000_000, 300_000),
      Self.source("curl", in: nil, start: 0, 0, 4_000_000),
      Self.source("mDNSResponder", in: nil, start: 700_000, 500_000, 2_000),
    ]
  }

  private static func source(
    _ name: String, in app: AppIdentity?, start received: Int64, _ sent: Int64,
    _ peakReceived: Int64
  ) -> Source {
    let path = "\(app.map { "\($0.path)/Contents/MacOS" } ?? "/usr/bin")/\(name)"
    let key = app.map { "app:\($0.bundleID ?? $0.path)|\(name)" } ?? "path:\(path)"
    return Source(
      process: ProcessIdentity(key: key, processName: name, executablePath: path, app: app),
      bytes: ByteCount(received: received, sent: sent),
      peak: ByteCount(received: peakReceived, sent: peakReceived / 20))
  }

  private mutating func nextSecond() -> TodaySnapshot {
    var processes: [ProcessUsage] = []
    for index in sources.indices {
      // Idle now and then, so that zero speeds appear too.
      let isIdle = Int.random(in: 0..<3) == 0
      let added =
        isIdle
        ? ByteCount.zero
        : ByteCount(
          received: .random(in: 0...sources[index].peak.received),
          sent: .random(in: 0...sources[index].peak.sent))
      sources[index].bytes += added
      processes.append(
        ProcessUsage(
          process: sources[index].process,
          bytes: sources[index].bytes,
          speed: ByteRate(received: Double(added.received), sent: Double(added.sent))))
    }

    let apps = Dictionary(grouping: processes, by: \.process.groupKey)
      .map { id, processes in
        AppUsage(
          id: id,
          name: processes[0].process.groupName,
          appPath: processes[0].process.app?.path,
          bytes: processes.reduce(.zero) { $0 + $1.bytes },
          speed: Self.sum(processes.map(\.speed)),
          processes: processes.sorted { $0.bytes.total > $1.bytes.total })
      }
      .filter { $0.bytes.total > 0 }
      .sorted { ($1.bytes.total, $0.name) < ($0.bytes.total, $1.name) }

    return TodaySnapshot(
      day: Calendar.current.startOfDay(for: Date()),
      status: .running,
      bytes: apps.reduce(.zero) { $0 + $1.bytes },
      speed: Self.sum(apps.map(\.speed)),
      apps: apps)
  }

  private static func sum(_ rates: [ByteRate]) -> ByteRate {
    ByteRate(
      received: rates.reduce(0) { $0 + $1.received }, sent: rates.reduce(0) { $0 + $1.sent })
  }
}
