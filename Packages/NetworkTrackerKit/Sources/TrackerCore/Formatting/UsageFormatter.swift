import Foundation

/// Stub: ignores the unit settings. T06 implements it.
public enum UsageFormatter {
  public static func amount(_ bytes: Int64, unit: AmountUnit, locale: Locale) -> String {
    "\(bytes.formatted(.number.locale(locale))) B"
  }

  public static func speed(_ bytesPerSecond: Double, unit: SpeedUnit, locale: Locale) -> String {
    "\(bytesPerSecond.formatted(.number.precision(.fractionLength(0)).locale(locale))) B/s"
  }
}
