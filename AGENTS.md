# AGENTS.md

Guide for any agent working on **Network Tracker**, a macOS menu bar app that shows how much network data each app has used today and saves the history.

Read this file completely, then open `TASKS.md`, find your task, and work only on that task.

## 1. Rules for agents

1. **Never write to git.** Do not commit, branch, stash, reset, push, or create pull requests, repositories or worktrees. The owner does all of that by hand. Reading (`git status`, `git diff`, `git log`) is fine.
2. **Edit only the files your task owns.** `TASKS.md` lists them. If you need a change elsewhere, describe it in your final report instead of making it.
3. **Do not change the shared interfaces** in section 6 unless your task says so. Other agents are building against them.
4. **Do not add dependencies.** GRDB is the only third-party package.
5. **Ask the owner before touching the system outside the repository**: installing to `/Applications`, registering a login item, using `sudo`, or changing system settings.
6. **Stop only processes you started**, by PID. Never run `killall nettop` or similar.
7. **Report honestly.** Say which checks you ran and their results. If you could not check something, say so.
8. When you finish, change only the `Status` line of your own task in `TASKS.md`.

## 2. Product

### First version

- Runs from the menu bar with an icon only. No Dock icon and no Cmd+Tab entry.
- **Left-click** on the icon opens a menu: Open app, Open settings, Quit app.
- **Right-click** (or Ctrl-click) opens the main window directly.
- **Main page**: today's total and the current overall speed at the top, then the list of apps.
  - One row per app: icon, name, today's total, and smaller download and upload amounts. Highest total first.
  - A row with several processes can be expanded to show each process.
  - A "Show live speed" switch at the top adds the current speed to every row.
- **Settings page**, inside the same window, with a back button:
  - Start at login (on by default)
  - Data unit: Automatic, MB, GB, TB
  - Speed unit: MB/s, Mbps
  - Theme: Automatic (follows the system), Light, Dark
  - Export all metrics as CSV or JSON
- Closing the window keeps tracking running. Only Quit app stops it.

### Planned for later: do not build now, but do not block

- A metrics dashboard, opened from a button in the main page header and shown as a page with a back button. It becomes a new `AppPage` case.
- A "quick view" shown when the menu bar icon is clicked. All status item clicks therefore go through one handler.

### Out of scope

App Store distribution, sandboxing, notarization, blocking traffic, separating internet from local traffic, and languages other than English.

## 3. Decisions

| Topic | Decision |
|---|---|
| Platform | macOS 26 or later; Swift 6 language mode; SwiftUI, with AppKit for the status item and window |
| Data source | One long-running `/usr/bin/nettop` process |
| Traffic counted | All interfaces except loopback, local network included |
| Today's total | Sum of the app list. Usage while the app is closed is not counted |
| "Today" | The current day in the Mac's local time zone |
| History | One record per process per hour, kept forever |
| Storage | SQLite through GRDB 7 (7.12.1 was the latest release on 2026-12-23) |
| Units | Decimal: 1 MB = 1,000,000 bytes. 1 Mbps = 1,000,000 bits per second |
| Automatic unit | Picks B, KB, MB, GB or TB for each value |
| Export | Raw bytes, whatever the unit settings are |
| Live speed switch | Off by default, remembered. The header always shows overall speed |
| Start at login | On by default, but registered automatically only when running from `/Applications` |
| Signing | Ad-hoc (`-`), no sandbox |
| Distribution | Public GitHub repository, MIT licence |
| Bundle ID | `io.github.macolmenerori.NetworkTracker` |
| Database file | `~/Library/Application Support/io.github.macolmenerori.NetworkTracker/usage.sqlite` |

## 4. nettop: read this before touching the collector

These results were measured on macOS 27.3.1 on 2026-12-23 and 2026-12-24. Ignoring them produces an app that looks correct but loses data or drains the battery.

1. **Never poll snapshots (`-L 1`).** A snapshot loses the bytes of connections that have closed. In a test, a process downloaded 2 MB and then disappeared from snapshots, while a continuous stream kept its cumulative total. Keep one process running.
2. **Stdin must stay open and must not be `/dev/null`.** With `/dev/null` as stdin, `nettop` used more than 100% CPU. With stdin held open, it used about 0.01 s of CPU in 10 s.
3. **Stdout must be a pseudo-terminal.** Through a pipe, 12 seconds of output arrived all at once when `nettop` exited. Through a pseudo-terminal, every sample arrived immediately.
4. No root access, entitlement or permission prompt was needed.
5. **The pseudo-terminal must be `nettop`'s controlling terminal.** Then `nettop` gets `SIGHUP` and exits when the app dies, even after `kill -9`. Otherwise it keeps running and uses a full CPU core.
   - Works: `posix_spawn` starts `/bin/sh` with `POSIX_SPAWN_SETSID`. The shell opens the slave by path and replaces itself with `nettop` through `exec`, so the PID stays the same and no wrapper remains.
   - Does not work: `POSIX_SPAWN_SETSID` with the slave opened by a `posix_spawn` file action.
   - Reset signals to their defaults when spawning. An ignored `SIGHUP` would be inherited.

Command:

```sh
/usr/bin/nettop -P -L 0 -s 1 -n -x -t external -J time,bytes_in,bytes_out
```

`-L 0` means "unlimited". It ran for 16 minutes (960 samples) without stopping.

Output, one block per second:

```
time,,bytes_in,bytes_out,
17:21:30.330095,apsd.393,108570,137660,
17:21:34.331848,curl.31970,5012632,544,
17:21:34.331850,Brave Browser H.1440,2236621,236181,
```

- A header row starts each sample.
- Lines end in `\n` when the pseudo-terminal is in raw mode, and in `\r\n` otherwise. Accept both.
- Names are truncated and can contain spaces and dots. Parse fields from the right, then split name and PID at the **last** dot.
- Counters are cumulative per process.
- The time column has no date. Use the arrival time instead.
- A live process stays in the stream after its connections close: one stayed for the full 16 minutes of a test. In that test, the six processes that left had all exited, and none returned. The counting rules below are also safe if one does.

Not verified yet:

- Whether collection continues without a restart after a real sleep and wake. Only the timer logic has been tested.
- The output format on macOS 26.

## 5. Architecture

```
nettop (pty) -> NettopCollector -> TrackingEngine -> UsageDatabase (SQLite)
                                        |
                                        v
                                  TodaySnapshot -> SwiftUI pages
```

```
NetworkTracker.xcodeproj        thin app target; uses synchronized folders
App/                            app delegate, status item, window, login item
  Composition/                  the only place that creates concrete modules
Packages/NetworkTrackerKit/
  Sources/
    TrackerCore/                Contracts/, Engine/, Formatting/
    TrackerCollector/           Nettop/, Identity/
    TrackerStorage/             Database/, Export/
    TrackerUI/                  Contracts/, Navigation/, MainPage/, SettingsPage/,
                                Settings/, Support/, PreviewSupport/
    TrackerTestSupport/         fakes for tests
  Tests/                        TrackerCoreTests, TrackerCollectorTests,
                                TrackerStorageTests, TrackerUITests
scripts/                        packaging
.github/workflows/              CI
```

**Dependencies:** `TrackerCollector`, `TrackerStorage`, `TrackerUI` and `TrackerTestSupport` depend on `TrackerCore` and not on each other. Only `TrackerStorage` imports GRDB. Only `App/Composition` connects the modules.

### Counting rules

The engine turns cumulative counters into usage. Download and upload are handled separately.

1. A batch with `startsSession == true` is a baseline. Remember its counters and count nothing. This may miss a little data but never counts it twice.
2. A PID and name first seen in a later batch counts in full.
3. For a known PID and name, count `new - previous`. If `new < previous`, the counter restarted, so count `new`.
4. If a process disappears from the stream, keep its last counters until the session ends. If it returns, rule 3 applies.
5. A new session clears all remembered counters.
6. Usage belongs to the local hour and day of the batch's `date`.
7. Speed is the counted bytes divided by the real time since the previous batch. It is zero for a baseline. Batches can have equal or almost equal dates. If less than 0.5 s has passed since the last speed calculation, keep the last speeds and carry the counted bytes into the next calculation. If the date went backwards, start the next calculation from this batch.
8. Processes with no usage today are left out of `AppUsage.processes`, just as apps with no usage are left out of the list.

### Saving

- Save when 60 s have passed since the last save, when the hour changes, when collection is interrupted, before sleep, before export, and on quit.
- If a save fails, keep the pending usage and try again at the next save. Never add the same usage twice.
- At launch, load today's saved usage so that the totals continue.
- At midnight, save the old day, then start an empty list.
- If the time zone changes, save, then reload today's usage for the new local day.
- Routine saves run in the background, one at a time. Counting continues during a slow save.

### Process identity

Look up the executable with `proc_pidpath` as soon as a process appears, because short-lived processes exit quickly.

| Case | `key` | Shown as |
|---|---|---|
| Inside an app bundle | `app:<bundle ID>\|<executable name>` | The app's name |
| App without a bundle ID | `app:<app path>\|<executable name>` | The app's name |
| WebKit process working for an app | `app:<that app's bundle ID>\|<executable name>` | That app's name |
| Any other executable | `path:<executable path>` | The process name |
| Lookup failed | `name:<nettop name>` | The nettop name |

- Use the **outermost** `.app` in the path, so that Brave's helpers belong to Brave Browser.
- A folder ending in `.app` counts as an app if it has a readable `Info.plist`, or if the next folder in the path is `Contents` or `Wrapper`. The second rule covers apps deleted while running.
- iPhone and iPad apps have no `Contents` folder. Read their `Info.plist` through the `WrappedBundle` link, and keep the outer `.app` as the app path.
- Safari, Mail and other apps download through `com.apple.WebKit.*` system processes. For these only, use the app of the process returned by `responsibility_get_pid_responsible_for_pid`. This function is private, so load it with `dlsym`. If it fails or the owner is not in an app, treat the process as any other executable.
- Do not use that function for other processes. It would count a tool started in a terminal as the terminal.
- Never put the full path in an app key. Brave's helper path contains its version number and would create a new entry after every update.
- For other executables, use the file name as the process name when it starts with the `nettop` name. Otherwise use the `nettop` name, because some tools install their binary under a version number.
- Known limitation: a command line tool whose path contains its version gets a new history entry after an update.

### Database, version 1

```sql
CREATE TABLE process (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  identity_key TEXT NOT NULL UNIQUE,
  process_name TEXT NOT NULL,
  executable_path TEXT,
  app_bundle_id TEXT,
  app_name TEXT,
  app_path TEXT
);

CREATE TABLE usage_hourly (
  process_id INTEGER NOT NULL REFERENCES process(id),
  hour_start INTEGER NOT NULL,           -- Unix seconds, start of the local hour
  bytes_in INTEGER NOT NULL DEFAULT 0,
  bytes_out INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (process_id, hour_start)
) WITHOUT ROWID;

CREATE INDEX usage_hourly_by_hour ON usage_hourly(hour_start);
```

Never edit a migration after it has been released. Add a new one.

## 6. Shared interfaces

T01 creates these exactly as written. The first block goes in `TrackerCore/Contracts/`.

```swift
import Foundation

/// Downloaded and uploaded bytes.
public struct ByteCount: Sendable, Hashable, Codable {
  public var received: Int64
  public var sent: Int64

  public static let zero = ByteCount(received: 0, sent: 0)
  public var total: Int64 { received + sent }

  public init(received: Int64, sent: Int64) {
    self.received = received
    self.sent = sent
  }

  public static func + (lhs: ByteCount, rhs: ByteCount) -> ByteCount {
    ByteCount(received: lhs.received + rhs.received, sent: lhs.sent + rhs.sent)
  }

  public static func += (lhs: inout ByteCount, rhs: ByteCount) { lhs = lhs + rhs }
}

/// Speed in bytes per second.
public struct ByteRate: Sendable, Hashable {
  public var received: Double
  public var sent: Double

  public static let zero = ByteRate(received: 0, sent: 0)
  public var total: Double { received + sent }

  public init(received: Double, sent: Double) {
    self.received = received
    self.sent = sent
  }
}

// MARK: - Collection

/// One nettop row. The counters are cumulative.
public struct ProcessSample: Sendable, Hashable {
  public var pid: Int32
  public var name: String
  public var counters: ByteCount

  public init(pid: Int32, name: String, counters: ByteCount) {
    self.pid = pid
    self.name = name
    self.counters = counters
  }
}

public struct SampleBatch: Sendable, Hashable {
  /// When the batch arrived.
  public var date: Date
  /// True for the first batch after nettop starts or restarts.
  public var startsSession: Bool
  public var samples: [ProcessSample]

  public init(date: Date, startsSession: Bool, samples: [ProcessSample]) {
    self.date = date
    self.startsSession = startsSession
    self.samples = samples
  }
}

public enum CollectorEvent: Sendable, Hashable {
  case batch(SampleBatch)
  /// Collection stopped and will be retried. The message is for the user.
  case interrupted(message: String)
}

public protocol UsageCollecting: Sendable {
  /// Starts collecting. Supports one consumer; cancelling it stops nettop.
  func events() -> AsyncStream<CollectorEvent>
}

// MARK: - Identity

public struct AppIdentity: Sendable, Hashable, Codable {
  public var bundleID: String?
  public var name: String
  public var path: String

  public init(bundleID: String?, name: String, path: String) {
    self.bundleID = bundleID
    self.name = name
    self.path = path
  }
}

public struct ProcessIdentity: Sendable, Hashable, Codable {
  /// Stable across launches and app updates. See "Process identity".
  public var key: String
  public var processName: String
  public var executablePath: String?
  public var app: AppIdentity?

  /// Processes with the same group key share one row in the list.
  public var groupKey: String {
    guard let app else { return key }
    return "app:\(app.bundleID ?? app.path)"
  }

  public var groupName: String { app?.name ?? processName }

  public init(key: String, processName: String, executablePath: String?, app: AppIdentity?) {
    self.key = key
    self.processName = processName
    self.executablePath = executablePath
    self.app = app
  }
}

public protocol ProcessIdentifying: Sendable {
  /// Never fails: falls back to the nettop name. Does not cache by PID.
  func identity(pid: Int32, nettopName: String) async -> ProcessIdentity
}

// MARK: - Storage

/// Usage of one process during one hour.
public struct HourlyUsage: Sendable, Hashable {
  public var process: ProcessIdentity
  public var hourStart: Date
  public var bytes: ByteCount

  public init(process: ProcessIdentity, hourStart: Date, bytes: ByteCount) {
    self.process = process
    self.hourStart = hourStart
    self.bytes = bytes
  }
}

public protocol UsageStoring: Sendable {
  /// Adds to existing records, in one transaction: all or nothing.
  func add(_ usage: [HourlyUsage]) async throws
  /// Records with `interval.start <= hourStart < interval.end`, oldest first.
  func usage(in interval: DateInterval) async throws -> [HourlyUsage]
  /// All records, oldest first, without loading them all into memory.
  func allUsage() -> AsyncThrowingStream<HourlyUsage, any Error>
}

public enum ExportFormat: String, Sendable, CaseIterable {
  case csv
  case json
}

public protocol UsageExporting: Sendable {
  /// Replaces the file at `url` only if the whole export succeeds.
  func export(_ format: ExportFormat, to url: URL) async throws
}

// MARK: - Tracking

public struct ProcessUsage: Sendable, Hashable, Identifiable {
  public var process: ProcessIdentity
  public var bytes: ByteCount
  public var speed: ByteRate
  public var id: String { process.key }

  public init(process: ProcessIdentity, bytes: ByteCount, speed: ByteRate) {
    self.process = process
    self.bytes = bytes
    self.speed = speed
  }
}

public struct AppUsage: Sendable, Hashable, Identifiable {
  /// The `groupKey` of its processes.
  public var id: String
  public var name: String
  public var appPath: String?
  public var bytes: ByteCount
  public var speed: ByteRate
  /// Highest total first.
  public var processes: [ProcessUsage]

  public init(
    id: String, name: String, appPath: String?, bytes: ByteCount, speed: ByteRate,
    processes: [ProcessUsage]
  ) {
    self.id = id
    self.name = name
    self.appPath = appPath
    self.bytes = bytes
    self.speed = speed
    self.processes = processes
  }
}

public enum TrackingStatus: Sendable, Hashable {
  case starting
  case running
  case interrupted(message: String)
}

public struct TodaySnapshot: Sendable, Hashable {
  /// Start of the local day.
  public var day: Date
  public var status: TrackingStatus
  public var bytes: ByteCount
  public var speed: ByteRate
  /// Highest total first; equal totals by name. Apps with no usage are left out.
  public var apps: [AppUsage]

  public init(
    day: Date, status: TrackingStatus, bytes: ByteCount, speed: ByteRate, apps: [AppUsage]
  ) {
    self.day = day
    self.status = status
    self.bytes = bytes
    self.speed = speed
    self.apps = apps
  }
}

public protocol UsageTracking: Sendable {
  func start() async
  /// Saves pending usage and stops collecting.
  func stop() async
  /// Saves pending usage now.
  func save() async throws
  /// Sends the current snapshot at once, then one per batch. Keeps only the
  /// newest unread snapshot. Supports several consumers.
  func snapshots() async -> AsyncStream<TodaySnapshot>
}

// MARK: - Preferences

public enum AmountUnit: String, Sendable, CaseIterable {
  case automatic, megabytes, gigabytes, terabytes
}

public enum SpeedUnit: String, Sendable, CaseIterable {
  case megabytesPerSecond, megabitsPerSecond
}

public enum AppTheme: String, Sendable, CaseIterable {
  case automatic, light, dark
}

// MARK: - Login item

public enum LoginItemStatus: Sendable, Hashable {
  case enabled
  case disabled
  /// Registered, but the user must allow it in System Settings.
  case requiresApproval
  case unavailable
}

@MainActor
public protocol LoginItemManaging: AnyObject {
  /// Always read from the system, never from saved preferences.
  var status: LoginItemStatus { get }
  func setEnabled(_ enabled: Bool) throws
  func openSystemSettings()
}
```

The second block goes in `TrackerUI/Contracts/`, except `AppSettings`, which goes in `TrackerUI/Settings/AppSettings.swift`. These files also import `TrackerCore`.

```swift
import Observation

public enum AppPage: Sendable, Hashable {
  case main
  case settings
}

@MainActor @Observable
public final class AppNavigation {
  public var page: AppPage = .main
  public init() {}
}

/// T01 writes this without persistence. T06 adds UserDefaults.
@MainActor @Observable
public final class AppSettings {
  public var amountUnit: AmountUnit = .automatic
  public var speedUnit: SpeedUnit = .megabytesPerSecond
  public var theme: AppTheme = .automatic
  public var showsLiveSpeed: Bool = false

  @ObservationIgnored private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }
}

/// Everything the pages need. Created in `App/Composition`.
@MainActor
public struct AppDependencies {
  public let tracker: any UsageTracking
  public let exporter: any UsageExporting
  public let loginItem: any LoginItemManaging
  public let settings: AppSettings
  public let navigation: AppNavigation

  public init(
    tracker: any UsageTracking, exporter: any UsageExporting,
    loginItem: any LoginItemManaging, settings: AppSettings, navigation: AppNavigation
  ) {
    self.tracker = tracker
    self.exporter = exporter
    self.loginItem = loginItem
    self.settings = settings
    self.navigation = navigation
  }
}
```

### Concrete types

T01 creates each as a stub with this initializer. The owning task fills it in without changing the signature.

| Type | Module | Initializer or function | Owner |
|---|---|---|---|
| `NettopCollector: UsageCollecting` | TrackerCollector | `init()` | T02 |
| `ProcessIdentityResolver: ProcessIdentifying` | TrackerCollector | `init()` | T03 |
| `AppIconProvider` (`@MainActor`) | TrackerUI | `init()`, `icon(forAppPath: String?) -> NSImage` | T03 |
| `UsageDatabase: UsageStoring` | TrackerStorage | `init(url: URL) throws` | T04 |
| `TrackingEngine: UsageTracking` (actor) | TrackerCore | `init(collector:identifier:store:calendar:now:)` | T05 |
| `UsageFormatter` (enum) | TrackerCore | `amount(_: Int64, unit: AmountUnit, locale: Locale) -> String`, `speed(_: Double, unit: SpeedUnit, locale: Locale) -> String` | T06 |
| `RootView` | TrackerUI | `init(dependencies: AppDependencies)` | T07 |
| `SystemLoginItem: LoginItemManaging` | App | `init()` | T07 |
| `MainPageView` | TrackerUI | `init(dependencies: AppDependencies)` | T09 |
| `SettingsPageView` | TrackerUI | `init(dependencies: AppDependencies)` | T10 |
| `UsageExporter: UsageExporting` | TrackerStorage | `init(store: any UsageStoring)` | T11 |

For `TrackingEngine`, `calendar` is `@Sendable () -> Calendar` and `now` is `@Sendable () -> Date`, so tests control time and a time zone change takes effect immediately.

## 7. Code rules

- Swift 6 language mode with no concurrency warnings. Do not use `@unchecked Sendable` or `nonisolated(unsafe)` without a comment that explains why it is safe.
- No force unwraps or `try!` outside tests.
- Bytes are always `Int64`. Convert to a unit only when formatting text.
- Do no file, database or process work on the main actor.
- Use system colours, materials and SF Symbols, so light and dark mode both work.
- Every control needs an accessibility label.
- Log with `Logger`, subsystem `io.github.macolmenerori.NetworkTracker`. The app itself makes no network requests and sends no data anywhere.
- Comments explain why, not what.
- Test with Swift Testing (`import Testing`). Unit tests must not depend on real network traffic, the real clock or real user files. Tests that start `nettop` go in a suite named `LiveNettopTests`, enabled only when `LIVE_NETTOP=1` is set.
- Check GRDB and Apple API details in current documentation instead of relying on memory.

## 8. Commands

Run from the repository root.

```sh
# Unit tests
swift test --package-path Packages/NetworkTrackerKit

# Tests that start the real nettop
LIVE_NETTOP=1 swift test --package-path Packages/NetworkTrackerKit --filter LiveNettopTests

# Build the app
xcodebuild -project NetworkTracker.xcodeproj -scheme NetworkTracker \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData build

# Run the built app
open build/DerivedData/Build/Products/Debug/NetworkTracker.app

# Check formatting; replace "lint --strict" with "format --in-place" to fix
xcrun swift format lint --strict --recursive App Packages/NetworkTrackerKit/Sources \
  Packages/NetworkTrackerKit/Tests Packages/NetworkTrackerKit/Package.swift

# Run the three checks above, then raise the version (patch, minor or major) and the build number
# in the Xcode project. Only when the owner asks. It does not write to git.
scripts/release.sh patch
```

The product file is `NetworkTracker.app`. Its display name is "Network Tracker".

## 9. Environment

- macOS 26 or later, and Xcode with Swift 6.2 or later. Developed with Xcode 27.3 and Swift 6.4.4.
- `swift format` ships with Xcode. Nothing needs to be installed with Homebrew.
- `xcodebuild -checkFirstLaunchStatus` must exit with 0. If it does not, the owner runs `sudo xcodebuild -runFirstLaunch`.
- No Apple Developer account or signing certificate is needed.
