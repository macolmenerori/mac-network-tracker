import Foundation
import Testing
import TrackerCore

@testable import TrackerStorage

/// Slow, so it runs only with `PERFORMANCE_TESTS=1`.
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["PERFORMANCE_TESTS"] == "1"),
  .timeLimit(.minutes(10)), .serialized)
struct UsageExporterPerformanceTests {
  @Test(arguments: ExportFormat.allCases)
  func exportsWithLittleMemory(format: ExportFormat) async throws {
    let file = TemporaryDatabase()
    let folder = try TemporaryFolder()
    let target = folder.url.appending(path: "usage")
    let database = try file.open()
    let processes = (0..<200).map { number in
      ProcessIdentity(
        key: "app:com.example.\(number)|Helper", processName: "Example Helper \(number)",
        executablePath: "/Applications/Example \(number).app/Contents/MacOS/Example Helper",
        app: AppIdentity(
          bundleID: "com.example.\(number)", name: "Example \(number)",
          path: "/Applications/Example \(number).app"))
    }
    for first in stride(from: 0, to: 2500, by: 20) {
      try await database.add(
        (first..<first + 20).flatMap { number in
          processes.map { usage($0, hour(number), 1_000_000, 1000) }
        })
    }

    let before = try memoryFootprint()
    let sampler = Task {
      var peak = before
      while !Task.isCancelled {
        peak = max(peak, try memoryFootprint())
        try? await Task.sleep(for: .milliseconds(5))
      }
      return peak
    }
    let clock = ContinuousClock()
    let start = clock.now
    try await UsageExporter(store: database).export(format, to: target)
    let duration = clock.now - start
    sampler.cancel()
    let added = try await sampler.value - before

    let size = try FileManager.default.attributesOfItem(atPath: target.path(percentEncoded: false))
    print(
      "\(format.rawValue): \(added / 1_000_000) MB of memory added, \(duration), "
        + "file of \((size[.size] as? Int ?? 0) / 1_000_000) MB")
    #expect(added < 100_000_000)

    // Counted line by line, because the file is large.
    var lines = 0
    for try await _ in target.lines { lines += 1 }
    #expect(lines == 500_000 + (format == .csv ? 1 : 2))
  }
}

/// What Activity Monitor shows as the memory of this process, in bytes.
private func memoryFootprint() throws -> Int {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(
    MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
  let result = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  guard result == KERN_SUCCESS else { throw CocoaError(.featureUnsupported) }
  return Int(info.phys_footprint)
}
