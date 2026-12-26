import Synchronization

/// A clock that moves only when a test advances it, like a clock that pauses during sleep.
final class ManualClock: Clock {
  struct Instant: InstantProtocol {
    var offset: Duration

    func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
    func duration(to other: Instant) -> Duration { other.offset - offset }
    static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
  }

  private struct Sleeper {
    var deadline: Instant
    var continuation: CheckedContinuation<Void, any Error>
  }

  private struct State {
    var now = Instant(offset: .zero)
    var nextID = 0
    var sleepers: [Int: Sleeper] = [:]
    var cancelled: Set<Int> = []
    var observers: [(deadline: Instant, continuation: CheckedContinuation<Void, Never>)] = []
  }

  private let state = Mutex(State())

  var now: Instant { state.withLock { $0.now } }
  var minimumResolution: Duration { .zero }

  func sleep(until deadline: Instant, tolerance: Duration?) async throws {
    let id = state.withLock { state in
      state.nextID += 1
      return state.nextID
    }
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation {
        (continuation: CheckedContinuation<Void, any Error>) in
        add(Sleeper(deadline: deadline, continuation: continuation), id: id)
      }
    } onCancel: {
      cancelSleeper(id: id)
    }
  }

  private func add(_ sleeper: Sleeper, id: Int) {
    state.withLock { state in
      if state.cancelled.remove(id) != nil {
        sleeper.continuation.resume(throwing: CancellationError())
      } else if sleeper.deadline <= state.now {
        sleeper.continuation.resume()
      } else {
        state.sleepers[id] = sleeper
        for observer in state.observers where observer.deadline == sleeper.deadline {
          observer.continuation.resume()
        }
        state.observers.removeAll { $0.deadline == sleeper.deadline }
      }
    }
  }

  private func cancelSleeper(id: Int) {
    state.withLock { state in
      if let sleeper = state.sleepers.removeValue(forKey: id) {
        sleeper.continuation.resume(throwing: CancellationError())
      } else {
        state.cancelled.insert(id)
      }
    }
  }

  func advance(by duration: Duration) {
    state.withLock { state in
      state.now = state.now.advanced(by: duration)
      for (id, sleeper) in state.sleepers where sleeper.deadline <= state.now {
        sleeper.continuation.resume()
        state.sleepers[id] = nil
      }
    }
  }

  /// Returns once something sleeps until exactly this long after the clock's start.
  func waitForSleeper(until offset: Duration) async {
    let deadline = Instant(offset: offset)
    await withCheckedContinuation { continuation in
      state.withLock { state in
        if state.sleepers.values.contains(where: { $0.deadline == deadline }) {
          continuation.resume()
        } else {
          state.observers.append((deadline, continuation))
        }
      }
    }
  }
}
