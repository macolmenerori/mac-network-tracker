import TrackerCore

extension AmountUnit {
  var label: String {
    switch self {
    case .automatic: "Automatic"
    case .megabytes: "MB"
    case .gigabytes: "GB"
    case .terabytes: "TB"
    }
  }
}

extension SpeedUnit {
  var label: String {
    switch self {
    case .megabytesPerSecond: "MB/s"
    case .megabitsPerSecond: "Mbps"
    }
  }
}

extension AppTheme {
  var label: String {
    switch self {
    case .automatic: "Automatic"
    case .light: "Light"
    case .dark: "Dark"
    }
  }
}
