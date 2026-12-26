import Foundation

/// Keeps today's usage, and the usage that is not in the store yet.
///
/// Today's usage is always `saved + inFlight + pending`, limited to the current day. Every byte is
/// in exactly one of the three, so a failed save or load can neither lose usage nor add it twice.
struct UsageLedger {
  private struct Record: Hashable {
    var key: String
    var hourStart: Date
  }

  private(set) var day: DateInterval
  /// True until the store's usage for `day` is part of `saved`.
  private(set) var needsLoad = true

  /// Usage of `day` that is in the store, by identity key.
  private var saved: [String: ByteCount] = [:]
  /// Usage that is being saved.
  private var inFlight: [Record: ByteCount] = [:]
  private var pending: [Record: ByteCount] = [:]
  /// The newest identity for each key in the dictionaries above.
  private var identities: [String: ProcessIdentity] = [:]

  init(day: DateInterval) {
    self.day = day
  }

  /// Today's usage of each process, without processes that used nothing.
  var today: [(process: ProcessIdentity, bytes: ByteCount)] {
    var totals = saved
    for (record, bytes) in inFlight where isToday(record) {
      totals[record.key, default: .zero] += bytes
    }
    for (record, bytes) in pending where isToday(record) {
      totals[record.key, default: .zero] += bytes
    }
    return totals.compactMap { key, bytes in
      guard bytes != .zero, let process = identities[key] else { return nil }
      return (process, bytes)
    }
  }

  mutating func add(_ bytes: ByteCount, of process: ProcessIdentity, hourStart: Date) {
    guard bytes != .zero else { return }
    identities[process.key] = process
    pending[Record(key: process.key, hourStart: hourStart), default: .zero] += bytes
  }

  /// Moves to another day, or to other limits of the same day after a time zone change.
  mutating func setDay(_ newDay: DateInterval) {
    guard newDay != day else { return }
    day = newDay
    saved = [:]
    needsLoad = true
    let usedKeys = Set(inFlight.keys.map(\.key)).union(pending.keys.map(\.key))
    identities = identities.filter { usedKeys.contains($0.key) }
  }

  // MARK: - Saving

  /// Returns the unsaved usage. Call `finishSave(succeeded:)` before calling this again.
  mutating func beginSave() -> [HourlyUsage] {
    assert(inFlight.isEmpty, "Another save is still running")
    inFlight = pending
    pending = [:]
    return inFlight.compactMap { record, bytes in
      identities[record.key].map {
        HourlyUsage(process: $0, hourStart: record.hourStart, bytes: bytes)
      }
    }
  }

  mutating func finishSave(succeeded: Bool) {
    if succeeded {
      for (record, bytes) in inFlight where isToday(record) {
        saved[record.key, default: .zero] += bytes
      }
    } else {
      pending.merge(inFlight, uniquingKeysWith: +)
    }
    inFlight = [:]
  }

  // MARK: - Loading

  /// Replaces `saved` with the store's usage. No save may have run during the load. Returns false
  /// if the day has changed since the load began.
  mutating func finishLoad(_ usage: [HourlyUsage], of loadedDay: DateInterval) -> Bool {
    guard loadedDay == day else { return false }
    saved = [:]
    for item in usage {
      saved[item.process.key, default: .zero] += item.bytes
      // Usage counted since the launch has the newer identity.
      if identities[item.process.key] == nil { identities[item.process.key] = item.process }
    }
    needsLoad = false
    return true
  }

  private func isToday(_ record: Record) -> Bool {
    // `DateInterval.contains` includes the end, which belongs to tomorrow.
    day.start <= record.hourStart && record.hourStart < day.end
  }
}
