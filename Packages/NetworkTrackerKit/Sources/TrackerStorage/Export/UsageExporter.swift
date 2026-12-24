import Foundation
import TrackerCore

/// Stub: refuses to export. T11 implements it.
public final class UsageExporter: UsageExporting {
  private let store: any UsageStoring

  public init(store: any UsageStoring) {
    self.store = store
  }

  public func export(_ format: ExportFormat, to url: URL) async throws {
    throw CocoaError(.featureUnsupported)
  }
}
