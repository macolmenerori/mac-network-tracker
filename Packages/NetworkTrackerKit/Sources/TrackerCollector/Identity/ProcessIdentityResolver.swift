import TrackerCore

/// Stub: always uses the fallback for a failed lookup. T03 implements it.
public final class ProcessIdentityResolver: ProcessIdentifying {
  public init() {}

  public func identity(pid: Int32, nettopName: String) async -> ProcessIdentity {
    ProcessIdentity(
      key: "name:\(nettopName)", processName: nettopName, executablePath: nil, app: nil)
  }
}
