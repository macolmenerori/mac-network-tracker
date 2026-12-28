import Foundation
import Testing
import TrackerCore

struct UsageFormatterTests {
  private let english = Locale(identifier: "en_US")
  private let german = Locale(identifier: "de_DE")

  // MARK: - Amounts

  @Test(arguments: [
    (0, "0 B"),
    (1, "1 B"),
    (500, "500 B"),
    (999, "999 B"),
    (1_000, "1 KB"),
    (1_499, "1 KB"),
    (1_500, "2 KB"),
    (950_000, "950 KB"),
    (999_499, "999 KB"),
    (999_500, "1.0 MB"),
    (1_250_000, "1.3 MB"),
    (995_000_000, "995.0 MB"),
    (999_949_999, "999.9 MB"),
    (999_950_000, "1.00 GB"),
    (999_999_999, "1.00 GB"),
    (999_994_999_999, "999.99 GB"),
    (999_995_000_000, "1.000 TB"),
    (1_234_567_000_000_000, "1,234.567 TB"),
    (Int64.max, "9,223,372.037 TB"),
  ])
  func automaticAmount(bytes: Int64, expected: String) {
    #expect(UsageFormatter.amount(bytes, unit: .automatic, locale: english) == expected)
  }

  @Test(arguments: [
    (0, AmountUnit.megabytes, "0.0 MB"),
    (1, .megabytes, "<0.1 MB"),
    (49_999, .megabytes, "<0.1 MB"),
    (50_000, .megabytes, "0.1 MB"),
    (1_234_567_800_000, .megabytes, "1,234,567.8 MB"),
    (0, .gigabytes, "0.00 GB"),
    (1, .gigabytes, "<0.01 GB"),
    (4_999_999, .gigabytes, "<0.01 GB"),
    (5_000_000, .gigabytes, "0.01 GB"),
    (1_500_000_000, .gigabytes, "1.50 GB"),
    (0, .terabytes, "0.000 TB"),
    (1, .terabytes, "<0.001 TB"),
    (499_999_999, .terabytes, "<0.001 TB"),
    (500_000_000, .terabytes, "0.001 TB"),
    (Int64.max, .terabytes, "9,223,372.037 TB"),
  ])
  func fixedAmount(bytes: Int64, unit: AmountUnit, expected: String) {
    #expect(UsageFormatter.amount(bytes, unit: unit, locale: english) == expected)
  }

  @Test(arguments: [
    (1_250_000, AmountUnit.automatic, "1,3 MB"),
    (1, .gigabytes, "<0,01 GB"),
    (1_234_567_800_000, .megabytes, "1.234.567,8 MB"),
  ])
  func amountUsesTheLocale(bytes: Int64, unit: AmountUnit, expected: String) {
    #expect(UsageFormatter.amount(bytes, unit: unit, locale: german) == expected)
  }

  @Test(arguments: [-1, Int64.min])
  func negativeAmountIsZero(bytes: Int64) {
    #expect(UsageFormatter.amount(bytes, unit: .automatic, locale: english) == "0 B")
    #expect(UsageFormatter.amount(bytes, unit: .gigabytes, locale: english) == "0.00 GB")
  }

  // MARK: - Speeds

  @Test(arguments: [
    (0, SpeedUnit.megabytesPerSecond, "0.0 MB/s"),
    (0.5, .megabytesPerSecond, "<0.1 MB/s"),
    (49_999, .megabytesPerSecond, "<0.1 MB/s"),
    (50_000, .megabytesPerSecond, "0.1 MB/s"),
    (1_000_000, .megabytesPerSecond, "1.0 MB/s"),
    (1_250_000_000, .megabytesPerSecond, "1,250.0 MB/s"),
    (0, .megabitsPerSecond, "0.0 Mbps"),
    (0.5, .megabitsPerSecond, "<0.1 Mbps"),
    (6_249, .megabitsPerSecond, "<0.1 Mbps"),
    (6_250, .megabitsPerSecond, "0.1 Mbps"),
    (1_000_000, .megabitsPerSecond, "8.0 Mbps"),
  ])
  func speed(bytesPerSecond: Double, unit: SpeedUnit, expected: String) {
    #expect(UsageFormatter.speed(bytesPerSecond, unit: unit, locale: english) == expected)
  }

  @Test func speedUsesTheLocale() {
    #expect(
      UsageFormatter.speed(1_500_000, unit: .megabytesPerSecond, locale: german) == "1,5 MB/s")
    #expect(UsageFormatter.speed(1, unit: .megabitsPerSecond, locale: german) == "<0,1 Mbps")
  }

  @Test(arguments: [-1, Double.nan, .infinity, -.infinity])
  func invalidSpeedIsZero(bytesPerSecond: Double) {
    #expect(
      UsageFormatter.speed(bytesPerSecond, unit: .megabytesPerSecond, locale: english)
        == "0.0 MB/s")
  }
}
