/// Downloaded and uploaded bytes.
public struct ByteCount: Sendable, Hashable, Codable {
  public var received: Int64
  public var sent: Int64

  public static let zero = ByteCount(received: 0, sent: 0)
  public var total: Int64 { received + sent }

  public init(received: Int64, sent: Int64) {
    self.received = received
    self.sent = sent
  }

  public static func + (lhs: ByteCount, rhs: ByteCount) -> ByteCount {
    ByteCount(received: lhs.received + rhs.received, sent: lhs.sent + rhs.sent)
  }

  public static func += (lhs: inout ByteCount, rhs: ByteCount) { lhs = lhs + rhs }
}

/// Speed in bytes per second.
public struct ByteRate: Sendable, Hashable {
  public var received: Double
  public var sent: Double

  public static let zero = ByteRate(received: 0, sent: 0)
  public var total: Double { received + sent }

  public init(received: Double, sent: Double) {
    self.received = received
    self.sent = sent
  }
}
