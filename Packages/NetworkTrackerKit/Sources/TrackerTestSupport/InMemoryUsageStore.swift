import Foundation
import TrackerCore

public actor InMemoryUsageStore: UsageStoring {
  private struct RecordID: Hashable {
    var key: String
    var hourStart: Date
  }

  /// Close it to hold back `add(_:)` before anything is saved.
  public nonisolated let addGate = Gate()
  /// How often `add(_:)` was called, failures included.
  public private(set) var addCount = 0
  private var records: [RecordID: ByteCount] = [:]
  private var processes: [String: ProcessIdentity] = [:]
  private var nextAddError: (any Error)?
  private var nextReadError: (any Error)?

  public init() {}

  /// Makes the next `add(_:)` fail without saving anything.
  public func failNextAdd(with error: any Error) {
    nextAddError = error
  }

  /// Makes the next `usage(in:)` fail.
  public func failNextRead(with error: any Error) {
    nextReadError = error
  }

  /// All records, oldest first.
  public var allRecords: [HourlyUsage] {
    records
      .compactMap { id, bytes in
        processes[id.key].map { HourlyUsage(process: $0, hourStart: id.hourStart, bytes: bytes) }
      }
      .sorted { ($0.hourStart, $0.process.key) < ($1.hourStart, $1.process.key) }
  }

  public func add(_ usage: [HourlyUsage]) async throws {
    addCount += 1
    await addGate.pass()
    if let error = nextAddError {
      nextAddError = nil
      throw error
    }
    for item in usage {
      processes[item.process.key] = item.process
      records[RecordID(key: item.process.key, hourStart: item.hourStart), default: .zero] +=
        item.bytes
    }
  }

  public func usage(in interval: DateInterval) async throws -> [HourlyUsage] {
    if let error = nextReadError {
      nextReadError = nil
      throw error
    }
    // `DateInterval.contains` includes the end, but the contract excludes it.
    return allRecords.filter { interval.start <= $0.hourStart && $0.hourStart < interval.end }
  }

  public nonisolated func allUsage() -> AsyncThrowingStream<HourlyUsage, any Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        for record in await allRecords { continuation.yield(record) }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}
