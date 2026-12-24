import Foundation
import TrackerCore

/// Turns the output of one `nettop` session into batches. Accepts chunks split anywhere.
struct NettopParser {
  /// Compared as a whole: with other columns, download and upload could be mixed up.
  private static let header = "time,,bytes_in,bytes_out,"
  private static let newline = UInt8(ascii: "\n")

  /// Bytes after the last line break.
  private var partialLine: [UInt8] = []
  private var openBatch: SampleBatch?

  private(set) var headerCount = 0
  private(set) var skippedRowCount = 0

  /// Returns the batches that this chunk finished.
  mutating func consume(_ bytes: [UInt8], at date: Date) -> [SampleBatch] {
    var finished: [SampleBatch] = []
    partialLine += bytes
    while let end = partialLine.firstIndex(of: Self.newline) {
      var line = String(decoding: partialLine[..<end], as: UTF8.self)
      partialLine.removeSubrange(...end)
      if line.last == "\r" { line.removeLast() }

      if line == Self.header {
        if let openBatch { finished.append(openBatch) }
        openBatch = SampleBatch(date: date, startsSession: headerCount == 0, samples: [])
        headerCount += 1
      } else if openBatch != nil {
        // Rows without an open batch arrived late. The counters are cumulative, so the next
        // sample includes them.
        if let sample = Self.sample(from: line) {
          openBatch?.samples.append(sample)
        } else {
          skippedRowCount += 1
        }
      }
    }
    return finished
  }

  /// The first batch must wait for the next header. A row that missed the baseline would
  /// later look like a new process, and its whole counter would be counted as usage.
  var canFinishAfterSilence: Bool {
    guard let openBatch else { return false }
    return !openBatch.startsSession
  }

  mutating func finishAfterSilence() -> SampleBatch? {
    guard canFinishAfterSilence else { return nil }
    defer { openBatch = nil }
    return openBatch
  }

  /// Reads `time,name.pid,bytes_in,bytes_out,` from the right, because names can contain
  /// commas and dots.
  private static func sample(from line: String) -> ProcessSample? {
    let fields = line.split(separator: ",", omittingEmptySubsequences: false)
    guard fields.count >= 5, fields[fields.count - 1].isEmpty,
      let received = Int64(fields[fields.count - 3]), received >= 0,
      let sent = Int64(fields[fields.count - 2]), sent >= 0
    else { return nil }

    let process = fields[1..<(fields.count - 3)].joined(separator: ",")
    guard let dot = process.lastIndex(of: "."), dot != process.startIndex,
      let pid = Int32(process[process.index(after: dot)...]), pid >= 0
    else { return nil }

    return ProcessSample(
      pid: pid, name: String(process[..<dot]), counters: ByteCount(received: received, sent: sent))
  }
}
