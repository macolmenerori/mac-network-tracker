/// Holds callers back while closed, so that a test can act in the middle of an operation.
///
/// Waiting ignores task cancellation: always call `open()` before the test ends.
public actor Gate {
  private var isClosed = false
  private var blocked: [CheckedContinuation<Void, Never>] = []
  private var observers: [CheckedContinuation<Void, Never>] = []

  public init() {}

  public func close() {
    isClosed = true
  }

  /// Opens the gate and releases everyone who is waiting.
  public func open() {
    isClosed = false
    let released = blocked
    blocked = []
    for continuation in released { continuation.resume() }
  }

  /// Returns once someone is held back by the gate.
  public func waitUntilBlocked() async {
    guard blocked.isEmpty else { return }
    await withCheckedContinuation { observers.append($0) }
  }

  func pass() async {
    guard isClosed else { return }
    await withCheckedContinuation { continuation in
      blocked.append(continuation)
      let notified = observers
      observers = []
      for observer in notified { observer.resume() }
    }
  }
}
