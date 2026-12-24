import TrackerCore

/// Returns the identities a test sets, or the `name:` fallback.
public actor FakeIdentifier: ProcessIdentifying {
  public struct Lookup: Sendable, Hashable {
    public var pid: Int32
    public var name: String

    public init(pid: Int32, name: String) {
      self.pid = pid
      self.name = name
    }
  }

  /// Every lookup, in order.
  public private(set) var lookups: [Lookup] = []
  private var byName: [String: ProcessIdentity]
  private var byProcess: [Lookup: ProcessIdentity] = [:]

  public init(_ identitiesByName: [String: ProcessIdentity] = [:]) {
    byName = identitiesByName
  }

  /// Sets the identity for a name, or only for one process when `pid` is given.
  public func set(_ identity: ProcessIdentity, name: String, pid: Int32? = nil) {
    if let pid {
      byProcess[Lookup(pid: pid, name: name)] = identity
    } else {
      byName[name] = identity
    }
  }

  public func identity(pid: Int32, nettopName: String) async -> ProcessIdentity {
    let lookup = Lookup(pid: pid, name: nettopName)
    lookups.append(lookup)
    return byProcess[lookup] ?? byName[nettopName]
      ?? ProcessIdentity(
        key: "name:\(nettopName)", processName: nettopName, executablePath: nil, app: nil)
  }
}
