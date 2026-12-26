import AppKit
import Testing
import UniformTypeIdentifiers

@testable import TrackerUI

@MainActor
struct AppIconProviderTests {
  /// The icon drawn at 32 x 32. Two images of the same icon can hold different sizes, so their
  /// own data cannot be compared.
  private func pixels(_ image: NSImage) throws -> Data {
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 128, bitsPerPixel: 32))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
    return Data(bytes: try #require(bitmap.bitmapData), count: 32 * 128)
  }

  /// The path of an app that does not exist yet.
  private func newAppPath() -> String {
    FileManager.default.temporaryDirectory
      .appending(path: "AppIconProviderTests-\(UUID().uuidString).app")
      .path(percentEncoded: false)
  }

  @Test func processesAndMissingAppsHaveDifferentGenericIcons() throws {
    let provider = AppIconProvider()
    let process = try pixels(provider.icon(forAppPath: nil))
    let missing = try pixels(provider.icon(forAppPath: newAppPath()))
    #expect(process == (try pixels(NSWorkspace.shared.icon(for: .unixExecutable))))
    #expect(missing == (try pixels(NSWorkspace.shared.icon(for: .applicationBundle))))
    #expect(process != missing)
    #expect(process.contains { $0 != 0 })
  }

  @Test func iconsAreCachedOnceTheAppExists() throws {
    let provider = AppIconProvider()
    let path = newAppPath()
    let missing = provider.icon(forAppPath: path)
    #expect(provider.icon(forAppPath: path) === missing)

    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: path) }
    let icon = provider.icon(forAppPath: path)
    #expect(icon !== missing)
    #expect(provider.icon(forAppPath: path) === icon)
  }
}
