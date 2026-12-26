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
  /// Samples that arrived after silence had finished their batch.
  private var lateSamples: [ProcessSample] = []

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
        if let batch = closeBatch() { finished.append(batch) }
        openBatch = SampleBatch(date: date, startsSession: headerCount == 0, samples: [])
        headerCount += 1
      } else if headerCount > 0 {
        if let sample = Self.sample(from: line) {
          if openBatch == nil {
            lateSamples.append(sample)
          } else {
            openBatch?.samples.append(sample)
          }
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
    return closeBatch()
  }

  /// Adds the late samples of processes that are missing from this batch. They may have exited,
  /// and then no later row has their last bytes. Otherwise the newer row wins.
  private mutating func closeBatch() -> SampleBatch? {
    guard var batch = openBatch else { return nil }
    openBatch = nil
    for late in lateSamples
    where !batch.samples.contains(where: { $0.pid == late.pid && $0.name == late.name }) {
      batch.samples.append(late)
    }
    lateSamples = []
    return batch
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
