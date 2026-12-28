import Foundation

/// Turns bytes and speeds into text. Units are decimal: 1 MB = 1,000,000 bytes.
public enum UsageFormatter {
  public static func amount(_ bytes: Int64, unit: AmountUnit, locale: Locale) -> String {
    let bytes = Decimal(max(bytes, 0))
    let scale =
      switch unit {
      case .automatic: automaticScale(for: bytes)
      case .megabytes: Scale.megabytes
      case .gigabytes: Scale.gigabytes
      case .terabytes: Scale.terabytes
      }
    return text(for: bytes, scale: scale, locale: locale)
  }

  public static func speed(_ bytesPerSecond: Double, unit: SpeedUnit, locale: Locale) -> String {
    let bytes = bytesPerSecond.isFinite ? Decimal(max(bytesPerSecond, 0)) : 0
    return switch unit {
    case .megabytesPerSecond: text(for: bytes, scale: .megabytesPerSecond, locale: locale)
    case .megabitsPerSecond: text(for: bytes * 8, scale: .megabitsPerSecond, locale: locale)
    }
  }

  /// The smallest unit that does not display 1000 or more, so that 999,999,999 bytes is
  /// "1.00 GB" and not "1,000.0 MB", while 950,000 bytes keeps its precision as "950 KB".
  private static func automaticScale(for bytes: Decimal) -> Scale {
    let smallerScales = [Scale.bytes, .kilobytes, .megabytes, .gigabytes]
    return smallerScales.first { $0.rounded(bytes) < 1000 } ?? .terabytes
  }

  private static func text(for value: Decimal, scale: Scale, locale: Locale) -> String {
    let rounded = scale.rounded(value)
    let roundsToZero = rounded == 0 && value > 0
    let number = (roundsToZero ? scale.smallestValue : rounded).formatted(
      .number.precision(.fractionLength(scale.decimals)).locale(locale))
    return "\(roundsToZero ? "<" : "")\(number) \(scale.symbol)"
  }
}

private struct Scale {
  let symbol: String
  let size: Decimal
  let decimals: Int

  static let bytes = Scale(symbol: "B", size: 1, decimals: 0)
  static let kilobytes = Scale(symbol: "KB", size: 1_000, decimals: 0)
  static let megabytes = Scale(symbol: "MB", size: 1_000_000, decimals: 1)
  static let gigabytes = Scale(symbol: "GB", size: 1_000_000_000, decimals: 2)
  static let terabytes = Scale(symbol: "TB", size: 1_000_000_000_000, decimals: 3)

  static let megabytesPerSecond = Scale(symbol: "MB/s", size: 1_000_000, decimals: 1)
  static let megabitsPerSecond = Scale(symbol: "Mbps", size: 1_000_000, decimals: 1)

  /// The smallest value above zero that this scale can display.
  var smallestValue: Decimal {
    Decimal(sign: .plus, exponent: -decimals, significand: 1)
  }

  /// Exact halves round up. The format style's default would round them to the even digit.
  func rounded(_ value: Decimal) -> Decimal {
    var scaled = value / size
    var result = Decimal()
    NSDecimalRound(&result, &scaled, decimals, .plain)
    return result
  }
}
