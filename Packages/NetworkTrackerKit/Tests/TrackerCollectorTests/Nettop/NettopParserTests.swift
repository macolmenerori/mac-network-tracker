import Foundation
import Testing
import TrackerCore

@testable import TrackerCollector

struct NettopParserTests {
  private let header = "time,,bytes_in,bytes_out,\n"
  private let start = Date(timeIntervalSince1970: 1_000)

  /// Parses the rows as the first sample of a session.
  private func samples(_ rows: String) -> (samples: [ProcessSample], skipped: Int) {
    var parser = NettopParser()
    let batches = parser.consume(Array((header + rows + header).utf8), at: start)
    return (batches.first?.samples ?? [], parser.skippedRowCount)
  }

  @Test(arguments: [
    ("apsd.393", "apsd", 393),
    ("Brave Browser H.1440", "Brave Browser H", 1440),
    ("com.apple.WebKit.77", "com.apple.WebKit", 77),
    ("2.1.76.5000", "2.1.76", 5000),
    ("Foo, Inc., Agent.12", "Foo, Inc., Agent", 12),
    ("Señal.9", "Señal", 9),
    ("kernel_task.0", "kernel_task", 0),
  ])
  func readsNameAndPID(process: String, name: String, pid: Int32) {
    let result = samples("17:21:30.330095,\(process),5012632,544,\n")
    #expect(
      result.samples == [
        ProcessSample(pid: pid, name: name, counters: ByteCount(received: 5_012_632, sent: 544))
      ])
    #expect(result.skipped == 0)
  }

  @Test func acceptsCarriageReturns() {
    var parser = NettopParser()
    let text = (header + "t,curl.1,2,3,\n" + header).replacingOccurrences(of: "\n", with: "\r\n")
    let batches = parser.consume(Array(text.utf8), at: start)
    #expect(batches.map(\.samples.count) == [1])
    #expect(parser.skippedRowCount == 0)
  }

  @Test(arguments: [
    "", "garbage", "t,curl.1,2,3", "t,curl.1,2,", "t,curl.1,-2,3,", "t,curl.1,2,-3,",
    "t,curl.1,x,3,", "t,curl.1,2.5,3,", "t,curl,2,3,", "t,curl.,2,3,", "t,.12,2,3,",
    "t,curl.-1,2,3,", "t,curl.99999999999,2,3,", "t,curl.1,99999999999999999999,3,",
  ])
  func skipsMalformedRows(row: String) {
    let result = samples("t,before.1,1,1,\n\(row)\nt,after.2,1,1,\n")
    #expect(result.samples.map(\.name) == ["before", "after"])
    #expect(result.skipped == 1)
  }

  @Test func readsValuesAbove4GB() {
    let result = samples("t,curl.1,5000000000,9223372036854775807,\n")
    #expect(result.samples.first?.counters == ByteCount(received: 5_000_000_000, sent: .max))
  }

  @Test func chunksCanBeSplitAnywhere() {
    let text = header + "t,Señal, x.y.7,10,20,\r\n" + header + "t,curl.8,30,40,\n" + header
    let bytes = Array(text.utf8)
    var whole = NettopParser()
    let expected = whole.consume(bytes, at: start)
    #expect(expected.map(\.samples.count) == [1, 1])

    for split in 0...bytes.count {
      var parser = NettopParser()
      let batches =
        parser.consume(Array(bytes[..<split]), at: start)
        + parser.consume(Array(bytes[split...]), at: start)
      #expect(batches == expected, "split at \(split)")
    }

    var byteByByte = NettopParser()
    #expect(bytes.flatMap { byteByByte.consume([$0], at: start) } == expected)
  }

  @Test func headerFinishesTheBatchAndSetsTheNextDate() {
    var parser = NettopParser()
    #expect(parser.consume(Array(header.utf8), at: start).isEmpty)
    #expect(parser.consume(Array("t,a.1,1,1,\n".utf8), at: start + 0.5).isEmpty)
    let first = parser.consume(Array(header.utf8), at: start + 1)
    let second = parser.consume(Array(header.utf8), at: start + 2)

    #expect(first.map(\.date) == [start])
    #expect(first.map(\.startsSession) == [true])
    #expect(second.map(\.date) == [start + 1])
    #expect(second.map(\.startsSession) == [false])
  }

  @Test func aSampleWithoutRowsGivesAnEmptyBatch() {
    var parser = NettopParser()
    let batches = parser.consume(Array((header + header).utf8), at: start)
    #expect(batches == [SampleBatch(date: start, startsSession: true, samples: [])])
  }

  @Test func silenceFinishesEveryBatchButTheFirst() {
    var parser = NettopParser()
    _ = parser.consume(Array((header + "t,a.1,1,1,\n").utf8), at: start)
    #expect(!parser.canFinishAfterSilence)
    #expect(parser.finishAfterSilence() == nil)

    // The late row still belongs to the first batch.
    let first = parser.consume(
      Array(("t,b.2,1,1,\n" + header + "t,a.1,2,2,\n").utf8), at: start + 1)
    #expect(first.first?.samples.map(\.name) == ["a", "b"])
    #expect(parser.canFinishAfterSilence)
    #expect(parser.finishAfterSilence()?.samples.map(\.name) == ["a"])
    #expect(parser.finishAfterSilence() == nil)
  }

  /// The late row may be the last one of a process that has exited.
  @Test func aLateRowIsAddedOnceToTheNextBatch() {
    var parser = NettopParser()
    _ = parser.consume(Array((header + header + "t,a.1,1,1,\n").utf8), at: start)
    #expect(parser.finishAfterSilence()?.samples.map(\.name) == ["a"])

    let text = "t,curl.2,9,8,\n" + header + "t,a.1,2,2,\n" + header + "t,a.1,3,3,\n" + header
    let batches = parser.consume(Array(text.utf8), at: start + 1)
    #expect(batches.map { $0.samples.map(\.name) } == [["a", "curl"], ["a"]])
    #expect(batches.first?.samples.last?.counters == ByteCount(received: 9, sent: 8))
  }

  @Test func aLateRowIsAddedToABatchFinishedBySilence() {
    var parser = NettopParser()
    _ = parser.consume(Array((header + header).utf8), at: start)
    #expect(parser.finishAfterSilence()?.samples == [])
    _ = parser.consume(Array(("t,curl.2,9,8,\n" + header + "t,a.1,2,2,\n").utf8), at: start + 1)
    #expect(parser.finishAfterSilence()?.samples.map(\.name) == ["a", "curl"])
  }

  @Test func malformedLateRowsAreCountedAsSkipped() {
    var parser = NettopParser()
    _ = parser.consume(Array((header + header).utf8), at: start)
    #expect(parser.finishAfterSilence() != nil)
    let batches = parser.consume(Array(("t,curl.2,x,8,\n" + header + header).utf8), at: start)
    #expect(batches.map(\.samples) == [[]])
    #expect(parser.skippedRowCount == 1)
  }

  @Test func aNewerRowReplacesALateRow() {
    var parser = NettopParser()
    _ = parser.consume(Array((header + header + "t,a.1,1,1,\nt,b.").utf8), at: start)
    #expect(parser.finishAfterSilence()?.samples.map(\.name) == ["a"])

    let late = parser.consume(
      Array(("2,1,1,\n" + header + "t,b.2,5,5,\n" + header).utf8), at: start)
    #expect(late.map { $0.samples.map(\.counters.received) } == [[5]])
    #expect(parser.skippedRowCount == 0)
  }

  @Test func ignoresOutputBeforeTheFirstHeader() {
    var parser = NettopParser()
    let batches = parser.consume(Array(("noise\nt,a.1,1,1,\n" + header + header).utf8), at: start)
    #expect(batches.map(\.samples) == [[]])
  }
}
