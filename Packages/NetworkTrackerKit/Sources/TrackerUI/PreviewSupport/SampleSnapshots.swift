#if DEBUG
  import Foundation
  import TrackerCore

  extension TodaySnapshot {
    /// Several apps, one of them with several processes and one with a very long name.
    static let sample = TodaySnapshot(
      status: .running,
      apps: [
        AppUsage(
          app: AppIdentity(
            bundleID: "com.example.browser", name: "Example Browser",
            path: "/Applications/Example Browser.app"),
          processes: [
            ("Example Browser Helper", 1_840_000_000, 96_000_000, 2_400_000, 85_000),
            ("Example Browser", 212_000_000, 18_500_000, 12_000, 4_000),
            ("Example Browser Updater", 45_000_000, 310_000, 0, 0),
          ]),
        AppUsage(
          app: AppIdentity(
            bundleID: "com.example.backup",
            name: "Extraordinarily Long Application Name That Cannot Possibly Fit in One Row",
            path: "/Applications/Long Name.app"),
          processes: [("backup-agent", 3_200_000, 734_000_000, 1_500, 5_600_000)]),
        AppUsage(app: nil, processes: [("curl", 104_857_600, 21_400, 0, 0)]),
        AppUsage(app: nil, processes: [("mDNSResponder", 734_000, 512_000, 320, 180)]),
        AppUsage(app: nil, processes: [("ntpd", 96, 48, 0, 0)]),
      ])

    static let sampleEmpty = TodaySnapshot(status: .running, apps: [])

    static let sampleInterrupted: TodaySnapshot = {
      var apps = sample.apps
      for app in apps.indices {
        apps[app].speed = .zero
        for process in apps[app].processes.indices {
          apps[app].processes[process].speed = .zero
        }
      }
      return TodaySnapshot(
        status: .interrupted(message: "Network data is unavailable. Trying again."), apps: apps)
    }()

    /// Adds up the apps, so that samples always agree with themselves.
    private init(status: TrackingStatus, apps: [AppUsage]) {
      self.init(
        day: Calendar.current.startOfDay(for: Date()),
        status: status,
        bytes: apps.reduce(.zero) { $0 + $1.bytes },
        speed: ByteRate(
          received: apps.reduce(0) { $0 + $1.speed.received },
          sent: apps.reduce(0) { $0 + $1.speed.sent }),
        apps: apps)
    }
  }

  extension AppUsage {
    fileprivate typealias SampleProcess = (
      name: String, received: Int64, sent: Int64, receivedSpeed: Double, sentSpeed: Double
    )

    fileprivate init(app: AppIdentity?, processes samples: [SampleProcess]) {
      let processes = samples.map { sample in
        let path = "\(app.map { "\($0.path)/Contents/MacOS" } ?? "/usr/bin")/\(sample.name)"
        let key = app.map { "app:\($0.bundleID ?? $0.path)|\(sample.name)" } ?? "path:\(path)"
        return ProcessUsage(
          process: ProcessIdentity(
            key: key, processName: sample.name, executablePath: path, app: app),
          bytes: ByteCount(received: sample.received, sent: sample.sent),
          speed: ByteRate(received: sample.receivedSpeed, sent: sample.sentSpeed))
      }
      self.init(
        id: processes.first?.process.groupKey ?? "",
        name: processes.first?.process.groupName ?? "",
        appPath: app?.path,
        bytes: processes.reduce(.zero) { $0 + $1.bytes },
        speed: ByteRate(
          received: processes.reduce(0) { $0 + $1.speed.received },
          sent: processes.reduce(0) { $0 + $1.speed.sent }),
        processes: processes)
    }
  }
#endif
