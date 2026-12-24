import Foundation

/// Usage of one process during one hour.
public struct HourlyUsage: Sendable, Hashable {
  public var process: ProcessIdentity
  public var hourStart: Date
  public var bytes: ByteCount

  public init(process: ProcessIdentity, hourStart: Date, bytes: ByteCount) {
    self.process = process
    self.hourStart = hourStart
    self.bytes = bytes
  }
}

public protocol UsageStoring: Sendable {
  /// Adds to existing records, in one transaction: all or nothing.
  func add(_ usage: [HourlyUsage]) async throws
  /// Records with `interval.start <= hourStart < interval.end`, oldest first.
  func usage(in interval: DateInterval) async throws -> [HourlyUsage]
  /// All records, oldest first, without loading them all into memory.
  func allUsage() -> AsyncThrowingStream<HourlyUsage, any Error>
}

public enum ExportFormat: String, Sendable, CaseIterable {
  case csv
  case json
}

public protocol UsageExporting: Sendable {
  /// Replaces the file at `url` only if the whole export succeeds.
  func export(_ format: ExportFormat, to url: URL) async throws
}
