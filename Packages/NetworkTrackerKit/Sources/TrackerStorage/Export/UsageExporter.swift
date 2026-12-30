import Foundation
import TrackerCore

/// Writes the whole history to a file, a few records at a time.
public final class UsageExporter: UsageExporting {
  private static let chunkSize = 64 * 1024

  private let store: any UsageStoring
  private let timeZone: @Sendable () -> TimeZone
  private let now: @Sendable () -> Date

  public convenience init(store: any UsageStoring) {
    self.init(store: store, timeZone: { .autoupdatingCurrent }, now: { Date() })
  }

  init(
    store: any UsageStoring, timeZone: @escaping @Sendable () -> TimeZone,
    now: @escaping @Sendable () -> Date
  ) {
    self.store = store
    self.timeZone = timeZone
    self.now = now
  }

  public func export(_ format: ExportFormat, to url: URL) async throws {
    var encoder = format.makeEncoder(exportedAt: now(), timeZone: timeZone())
    try await FileReplacement.replaceFile(at: url) { file in
      var buffer = Data(encoder.header.utf8)
      for try await record in store.allUsage() {
        buffer.append(contentsOf: encoder.encode(record).utf8)
        if buffer.count >= Self.chunkSize {
          try file.write(contentsOf: buffer)
          buffer.removeAll(keepingCapacity: true)
        }
      }
      buffer.append(contentsOf: encoder.footer.utf8)
      try file.write(contentsOf: buffer)
    }
  }
}
