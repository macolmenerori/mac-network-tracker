import Foundation
import GRDB
import TrackerCore

/// Stub: creates no file, holds no records and refuses to save. T04 implements it.
public final class UsageDatabase: UsageStoring {
  public init(url: URL) throws {}

  public func add(_ usage: [HourlyUsage]) async throws {
    // Succeeding here would make the caller drop usage that was never saved.
    throw CocoaError(.featureUnsupported)
  }

  public func usage(in interval: DateInterval) async throws -> [HourlyUsage] { [] }

  public func allUsage() -> AsyncThrowingStream<HourlyUsage, any Error> {
    AsyncThrowingStream { $0.finish() }
  }
}
