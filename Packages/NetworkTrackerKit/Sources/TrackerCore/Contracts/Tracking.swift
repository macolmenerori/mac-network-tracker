import Foundation

public struct ProcessUsage: Sendable, Hashable, Identifiable {
  public var process: ProcessIdentity
  public var bytes: ByteCount
  public var speed: ByteRate
  public var id: String { process.key }

  public init(process: ProcessIdentity, bytes: ByteCount, speed: ByteRate) {
    self.process = process
    self.bytes = bytes
    self.speed = speed
  }
}

public struct AppUsage: Sendable, Hashable, Identifiable {
  /// The `groupKey` of its processes.
  public var id: String
  public var name: String
  public var appPath: String?
  public var bytes: ByteCount
  public var speed: ByteRate
  /// Highest total first.
  public var processes: [ProcessUsage]

  public init(
    id: String, name: String, appPath: String?, bytes: ByteCount, speed: ByteRate,
    processes: [ProcessUsage]
  ) {
    self.id = id
    self.name = name
    self.appPath = appPath
    self.bytes = bytes
    self.speed = speed
    self.processes = processes
  }
}

public enum TrackingStatus: Sendable, Hashable {
  case starting
  case running
  case interrupted(message: String)
}

public struct TodaySnapshot: Sendable, Hashable {
  /// Start of the local day.
  public var day: Date
  public var status: TrackingStatus
  public var bytes: ByteCount
  public var speed: ByteRate
  /// Highest total first; equal totals by name. Apps with no usage are left out.
  public var apps: [AppUsage]

  public init(
    day: Date, status: TrackingStatus, bytes: ByteCount, speed: ByteRate, apps: [AppUsage]
  ) {
    self.day = day
    self.status = status
    self.bytes = bytes
    self.speed = speed
    self.apps = apps
  }
}

public protocol UsageTracking: Sendable {
  func start() async
  /// Saves pending usage and stops collecting.
  func stop() async
  /// Saves pending usage now.
  func save() async throws
  /// Sends the current snapshot at once, then one per batch. Keeps only the
  /// newest unread snapshot. Supports several consumers.
  func snapshots() async -> AsyncStream<TodaySnapshot>
}
