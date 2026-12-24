import Foundation
import TrackerCore

/// Records exports without writing any file.
public actor FakeExporter: UsageExporting {
  public struct Request: Sendable, Hashable {
    public var format: ExportFormat
    public var url: URL

    public init(format: ExportFormat, url: URL) {
      self.format = format
      self.url = url
    }
  }

  /// Close it to keep an export running.
  public nonisolated let gate = Gate()
  /// Every request, failures included.
  public private(set) var requests: [Request] = []
  private var nextError: (any Error)?

  public init() {}

  /// Makes the next export fail.
  public func failNextExport(with error: any Error) {
    nextError = error
  }

  public func export(_ format: ExportFormat, to url: URL) async throws {
    requests.append(Request(format: format, url: url))
    await gate.pass()
    if let error = nextError {
      nextError = nil
      throw error
    }
  }
}
