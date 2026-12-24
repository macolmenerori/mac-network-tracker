public enum AmountUnit: String, Sendable, CaseIterable {
  case automatic, megabytes, gigabytes, terabytes
}

public enum SpeedUnit: String, Sendable, CaseIterable {
  case megabytesPerSecond, megabitsPerSecond
}

public enum AppTheme: String, Sendable, CaseIterable {
  case automatic, light, dark
}
