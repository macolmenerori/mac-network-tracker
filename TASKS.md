# TASKS.md

Tasks for the first version of Network Tracker. Read `AGENTS.md` before starting: it holds the rules, measured `nettop` behaviour, shared interfaces and commands.

## How to use this file

**Agents:** take one task whose dependencies are all `Done`. Edit only the files it owns. When its checks pass, set its status to `Ready for review` and report what you changed, which checks you ran with their results, and anything left open. Never write to git.

**Owner:** review, commit, open the pull request, merge, then set the status to `Done`. Merge a whole wave before starting the next one.

Status values: `Todo`, `In progress`, `Ready for review`, `Done`, `Blocked: <reason>`.

### Running tasks in parallel

Tasks in the same wave own different files, but unfinished code in one task can still break another's build. For parallel work, the owner creates one worktree per task after the previous wave is merged:

```sh
git worktree add ../network-tracker-T02 -b task/T02-collector master
```

Start each agent inside its own worktree. After merging, remove it with `git worktree remove ../network-tracker-T02`. Without worktrees, run the tasks one at a time. The main branch is called `master`.

### Overview

| Wave | Task                         | Depends on    |
| ---- | ---------------------------- | ------------- |
| 0    | T00 Environment              | none          |
| 0    | T01 Scaffold and contracts   | T00           |
| 1    | T02 Collector                | T01           |
| 1    | T03 App identity and icons   | T01           |
| 1    | T04 Storage                  | T01           |
| 1    | T05 Tracking engine          | T01           |
| 1    | T06 Units and saved settings | T01           |
| 1    | T07 App shell                | T01           |
| 1    | T08 CI and packaging         | T01           |
| 2    | T09 Main page                | T03, T06, T07 |
| 2    | T10 Settings page            | T06, T07      |
| 2    | T11 Export                   | T04           |
| 3    | T12 Integration              | T02 to T11    |
| 3    | T13 README and app icon      | T08           |
| 4    | T14 Acceptance test          | T12, T13      |

T02 carries the most technical risk. If you run wave 1 one task at a time, do T02 first.

### Checks for every task

In addition to its own checks, every task that changes code must pass the unit tests, the app build and the format check from `AGENTS.md` section 8. Paths below starting with `Kit/` mean `Packages/NetworkTrackerKit/`.

---

## Wave 0

### T00 Environment

- **Status:** Done
- **Depends on:** none
- **Owns:** no files

**Goal:** confirm that the Mac can build the project.

On 2026-12-23 Xcode 27.3, Swift 6.4.4, the macOS 27.3 SDK and `swift format` were present and the Xcode licence was accepted. Xcode's first-launch setup was incomplete.

**Steps**

1. The owner runs `sudo xcodebuild -runFirstLaunch`. It needs an administrator password, so an agent must not run it.
2. An agent runs the checks below.

**Done when**

- `xcodebuild -checkFirstLaunchStatus; echo $?` prints `0`.
- `xcodebuild -version` and `swift --version` succeed, with Swift 6.2 or later.
- `xcrun swift format --version` succeeds.

### T01 Scaffold and contracts

- **Status:** Done
- **Depends on:** T00
- **Owns:** every file in the initial project structure. Ownership then passes to the tasks below.

**Goal:** a project that builds, runs and passes its tests, with every shared interface in place, so that all wave 1 tasks can start at once.

**Steps**

1. Create the package at `Kit/` with tools version 6.2, platform macOS 26, Swift 6 language mode, and the targets and dependencies from `AGENTS.md` section 5. Add GRDB with `from: "7.12.1"`. `TrackerTestSupport` must be a library product, because the app uses it until T12.
2. Copy the interfaces from `AGENTS.md` section 6 exactly.
3. Create a stub for every type in the "Concrete types" table. Stubs compile and do something harmless, such as returning an empty stream or a placeholder view. They must not crash.
4. In `TrackerTestSupport`, create controllable fakes: `FakeCollector`, `FakeIdentifier`, `InMemoryUsageStore`, `FakeTracker`, `FakeExporter` and `FakeLoginItem`.
5. In `Kit/Sources/TrackerUI/PreviewSupport/`, add sample snapshots inside `#if DEBUG`: normal, empty, and interrupted. Include an app with several processes and a very long name.
6. Create `NetworkTracker.xcodeproj` with one app target that uses a synchronized folder for `App/`, so that adding files does not change the project file. Include a shared scheme.
7. Build settings: deployment target 26.0, Swift 6, bundle ID from `AGENTS.md`, display name "Network Tracker", generated Info.plist, `LSUIElement` on, sandbox off, ad-hoc signing (`-`), version 0.1.0, build 1.
8. Create `App/NetworkTrackerApp.swift`, `App/AppDelegate.swift`, `App/SystemLoginItem.swift`, `App/Assets.xcassets`, and `App/Composition/AppComposition.swift`, which builds `AppDependencies` from fakes for now.
9. Add at least one passing test to each test target.

**Done when**

- Unit tests, app build and format check all pass.
- The app launches with no Dock icon and keeps running. Quit it by its PID.
- Both `Package.resolved` files exist and are not ignored by git.
- Adding a new Swift file under `App/` compiles without editing the project file. Remove the test file afterwards.
- `git status` shows no build output or user data.

---

## Wave 1

### T02 Collector

- **Status:** Done
- **Depends on:** T01
- **Owns:** `Kit/Sources/TrackerCollector/Nettop/`, `Kit/Tests/TrackerCollectorTests/Nettop/`
- **Do not touch:** `Identity/`, contracts, `Package.swift`
- **Implements:** `NettopCollector: UsageCollecting`

**Goal:** turn one long-running `nettop` process into a reliable stream of batches. Read `AGENTS.md` section 4 first.

**Steps**

1. **Launcher.** Open a pseudo-terminal in raw mode. Start `nettop` with `posix_spawn`, using the pseudo-terminal's slave side for stdin and stdout. Close all other inherited descriptors.
2. **No orphans.** If the app is killed, `nettop` must exit. First try giving it its own session (`POSIX_SPAWN_SETSID`) and opening the slave by path in the child, so that it becomes the controlling terminal and closing the master sends `SIGHUP`. If that fails, use a small shell wrapper that kills `nettop` when its input closes. Record what worked in a code comment.
3. **Parser.** A pure type that accepts arbitrary chunks of bytes and returns batches. It follows the format rules in `AGENTS.md`, skips malformed rows and logs how many it skipped.
4. **Finishing a batch.** Finish when the next header arrives, or after 100 ms of silence. The first batch of a session must wait for the next header. Otherwise a late row would miss the baseline and its whole counter would be counted as usage.
5. **Batch date.** The time at which its header arrived.
6. **Restart.** If `nettop` exits, or no header arrives for 10 s, send `.interrupted`, stop it if needed, and restart after 1, 2, 4, 8 and so on up to 60 s. Reset the delay after 60 s of healthy output. The first batch after a restart has `startsSession == true`.
7. **Sleep.** Waking from sleep must not cause a false restart.
8. **Stop.** Cancelling the consumer terminates `nettop` and reaps it.
9. Confirm that `-L 0` runs without a limit.
10. Observe whether an idle process with no open connections ever leaves the stream, and report it.

**Unit tests:** names with spaces, several dots and commas; `\r\n` endings; a row split across chunks; malformed and negative values; an empty sample; both batch-finishing rules; restart delays using an injected clock.

**Live tests** (`LiveNettopTests`)

- Batches arrive about once per second.
- A download of 5 MB by a short-lived `curl` is measured within 5%.
- `nettop` uses less than 1% CPU over 30 s.
- After `kill -9` of a helper process that hosts the collector, its `nettop` is gone within 5 s. Check that exact PID.

**Done when** unit and live tests pass, and the report states the results for steps 2, 9 and 10. If orphans cannot be prevented, set the task to `Blocked` and explain, because the design would have to change.

### T03 App identity and icons

- **Status:** Done
- **Depends on:** T01
- **Owns:** `Kit/Sources/TrackerCollector/Identity/`, `Kit/Tests/TrackerCollectorTests/Identity/`, `Kit/Sources/TrackerUI/Support/AppIconProvider.swift`, `Kit/Tests/TrackerUITests/AppIconProviderTests.swift`
- **Do not touch:** `Nettop/`, contracts
- **Implements:** `ProcessIdentityResolver: ProcessIdentifying`, `AppIconProvider`

**Goal:** turn a PID into a readable, stable identity.

**Steps**

1. Get the path with `proc_pidpath`. Confirm that it works for processes owned by root and by other users.
2. Build the identity from the path with a pure function that follows the "Process identity" table in `AGENTS.md`, so it can be tested without real processes.
3. Read the app's name and bundle ID from its `Info.plist`: display name, then bundle name, then the file name without `.app`.
4. Cache app details by bundle path, never by PID, because PIDs are reused.
5. `AppIconProvider` returns the app's icon, or a generic icon for other processes and for apps that no longer exist. It caches icons by path.

**Unit tests**

- Brave's nested helper path gives Brave Browser, and two different version numbers give the same key.
- An app without a bundle ID, a system daemon, and a failed lookup.
- An executable whose file name is a version number keeps its `nettop` name.
- A folder with `.app` in the middle of its name is not treated as an app.
- Use temporary app bundles, not installed apps.

**Done when** the tests pass, and the report lists the identities found for the processes currently shown by one `nettop` snapshot. A snapshot is fine for this check.

### T04 Storage

- **Status:** Done
- **Depends on:** T01
- **Owns:** `Kit/Sources/TrackerStorage/Database/`, `Kit/Tests/TrackerStorageTests/Database/`
- **Do not touch:** `Export/`, contracts, `Package.swift`
- **Implements:** `UsageDatabase: UsageStoring`

**Goal:** save hourly usage safely and read it back efficiently.

**Steps**

1. Open the database with GRDB's `DatabasePool`, creating its folder if needed.
2. Create schema version 1 from `AGENTS.md` with `DatabaseMigrator`.
3. `add(_:)` writes everything in one transaction. It inserts or updates the process, then adds the bytes to the hourly record with an upsert.
4. Saving a known `identity_key` again updates its name and path columns, so an app update does not leave old details.
5. `usage(in:)` includes the start and excludes the end of the interval.
6. `allUsage()` reads in pages using the last seen (`hour_start`, `process_id`), so that it does not hold one long read open. Cancelling the consumer stops it.
7. Reject negative byte values with an error instead of saving them.

**Unit tests** (temporary folders)

- Adding twice to the same hour gives the sum.
- An error in the middle of a save leaves nothing behind.
- Interval edges, reopening the file, updated app details, and values above 4 GB.
- `allUsage()` returns every record once and in order across several pages.
- Saving while reading works.

**Done when** the tests pass, and a test with 500,000 records reads one day in under 100 ms. Keep the performance test disabled by default and report its result.

### T05 Tracking engine

- **Status:** Done
- **Depends on:** T01
- **Owns:** `Kit/Sources/TrackerCore/Engine/`, `Kit/Tests/TrackerCoreTests/Engine/`
- **Do not touch:** `Formatting/`, contracts
- **Implements:** `TrackingEngine: UsageTracking`

**Goal:** turn batches into today's totals, speeds and saved history. A mistake here gives wrong numbers everywhere, so test it thoroughly.

**Steps**

1. Put the counting rules from `AGENTS.md` section 5 in a pure, synchronous type.
2. The engine actor reads the collector, looks up identities for new processes, and keeps today's usage per identity and pending usage per identity and hour.
3. Remember identities by PID and name for the session. If a process counter restarts, look its identity up again.
4. Follow the "Saving" rules. Base the schedule on batch dates, not on timers.
5. Usage counted while a save is running must not be lost or saved twice. Actors can interleave at every `await`, so move pending usage out before saving and merge it back on failure.
6. `start()` loads today's saved usage first. Calling `start()` or `stop()` twice is harmless. If loading fails, keep tracking, log the error, and try again at the next save.
7. Build snapshots grouped by `groupKey` and sorted as the contract says.
8. On `.interrupted`, publish the status with zero speeds and keep the totals.

**Unit tests** (fakes and a controlled clock)

- Every counting rule, including a process that disappears and returns.
- A restart of `nettop` does not add usage twice.
- Two processes of one app share a row. Two PIDs with the same identity add up.
- Midnight, hour change, a time zone change, and both daylight saving changes.
- A failed save followed by a successful one. Usage arriving during a slow save.
- Speed with an irregular interval between batches.
- Speed with two batches that have the same date, and with a date that goes backwards.
- Continuing after a relaunch with saved usage.
- The snapshot total always equals the sum of its apps, and each app equals the sum of its processes.
- A slow consumer receives the newest snapshot, not a backlog.

**Done when** the tests pass repeatedly: `swift test --package-path Packages/NetworkTrackerKit --filter TrackerCoreTests`, 20 times in a row.

### T06 Units and saved settings

- **Status:** Done
- **Depends on:** T01
- **Owns:** `Kit/Sources/TrackerCore/Formatting/`, `Kit/Tests/TrackerCoreTests/Formatting/`, `Kit/Sources/TrackerUI/Settings/AppSettings.swift`, `Kit/Tests/TrackerUITests/AppSettingsTests.swift`
- **Do not touch:** `Engine/`, contracts, `SettingsPage/`
- **Implements:** `UsageFormatter`, persistence in `AppSettings`

**Goal:** consistent numbers everywhere, and settings that survive a restart.

**Steps**

1. Amounts are decimal. Automatic uses the smallest unit whose rounded value is below 1000, so 999,999,999 bytes shows as `1.00 GB` and 950,000 bytes as `950 KB`. TB has no upper limit.
2. Decimals: none for B and KB, one for MB, two for GB, three for TB. If a fixed unit would round a non-zero value to zero, show it as less than the smallest value, for example `<0.01 GB`.
3. Speeds: one decimal, in `MB/s` or `Mbps`. 1,000,000 bytes per second is `1.0 MB/s` or `8.0 Mbps`. Apply the same "less than" rule.
4. Use the given locale for decimal separators.
5. Save each setting to `UserDefaults` when it changes. Unknown saved values fall back to the default.

**Unit tests:** zero, one byte, each unit boundary and its rounding, very large values, a comma locale, every setting saved and reloaded, and an invalid saved value. Use a separate `UserDefaults` suite and remove it afterwards.

**Done when** the tests pass.

### T07 App shell

- **Status:** Done
- **Depends on:** T01
- **Owns:** `App/*.swift`, `Kit/Sources/TrackerUI/Navigation/`, `Kit/Tests/TrackerUITests/Navigation/`
- **Do not touch:** `App/Composition/`, `App/Assets.xcassets`, the project file, contracts
- **Implements:** `RootView`, `SystemLoginItem`, status item, window

**Goal:** everything around the pages: icon, clicks, window, navigation and start at login.

**Steps**

1. **Status item.** An `NSStatusItem` with a template SF Symbol and an accessibility label. Its button reacts to left and right mouse up, and both go through one handler.
2. **Clicks.** Left-click shows the menu. Right-click and Ctrl-click open the main window. Do not leave the menu attached to the status item, because it would then capture right-clicks too.
3. **Menu.** Open app shows the main page. Open settings shows the settings page in the same window. Quit app quits.
4. **Window.** One reusable `NSWindow` hosting `RootView`. About 420 x 600 points at first, resizable with a sensible minimum, and it remembers its frame. Opening it brings it to the front. Closing it keeps the app running and releases the view content, so that a closed window does no drawing work.
5. **RootView.** Switches on `AppNavigation.page`. It applies the theme to the whole window, and Automatic follows the system immediately.
6. **Keyboard.** Cmd+W, Cmd+Q and Cmd+comma work while the window is active.
7. **Single instance.** A second launch brings the first instance's window forward and exits before tracking starts.
8. **Start at login.** `SystemLoginItem` uses `SMAppService.mainApp`. On the first launch from `/Applications`, enable it once and remember that this was done, so that a later choice to turn it off is respected. Never register from another location automatically.
9. A launch at login must not open the window. A normal launch by the user opens it.
10. **Quit.** Leave a clear place for T12 to wait for the final save before the app exits.

**Unit tests:** which action each click gives, page navigation, and the first-launch decision for start at login. Put this logic in plain types.

**Manual checks**

- Both clicks and all menu entries, in light and dark mode.
- Start at login with ad-hoc signing. This requires copying the app to `/Applications` and logging out, so **ask the owner first**. The owner performs the logout.

**Done when** the tests pass and the manual results are reported. If start at login does not work with ad-hoc signing, report the exact status or error. Do not switch to another method without the owner's approval.

### T08 CI and packaging

- **Status:** Done
- **Depends on:** T01
- **Owns:** `.github/workflows/ci.yml`, `scripts/package.sh`
- **Do not touch:** the project file, source code

**Goal:** check every pull request, and create a zip for GitHub releases.

**Steps**

1. Look up which macOS runners GitHub currently offers and which Xcode versions they include. The project needs Swift 6.2 or later and a macOS 26 or later SDK. If no runner fits, set the task to `Blocked` for the CI part and finish the script.
2. The workflow runs on pull requests and on pushes to `master`. It selects an explicit Xcode version, then runs the format check, unit tests and app build. It has read-only permissions, uses no secrets, and cancels outdated runs. It does not run live tests.
3. `scripts/package.sh` makes a Release build, checks the ad-hoc signature with `codesign --verify --deep --strict`, and creates `dist/NetworkTracker-<version>.zip` with `ditto`, plus a SHA-256 file. The version comes from the built app.
4. Build for Apple silicon and Intel. If one fails, report it.
5. The script stops at the first error and never uploads anything.

**Done when**

- The script succeeds twice in a row, and the unzipped app passes `codesign --verify` and launches.
- The workflow is valid YAML, and each of its commands has been run locally. It can only be tested fully once the owner pushes it, so say this in the report.

---

## Wave 2

### T09 Main page

- **Status:** Done
- **Depends on:** T03, T06, T07
- **Owns:** `Kit/Sources/TrackerUI/MainPage/`, `Kit/Tests/TrackerUITests/MainPage/`
- **Do not touch:** `Navigation/`, `SettingsPage/`, `Settings/`, contracts
- **Implements:** `MainPageView`

**Goal:** show today's usage at a glance and make it easy to find what caused a spike.

**Steps**

1. **Header.** Today's total in large text, download and upload amounts, and the overall download and upload speed. A gear button opens settings. Leave room for the future dashboard button, but do not add it.
2. **Switch.** "Show live speed", connected to `AppSettings.showsLiveSpeed`.
3. **List.** Icon, name, total, and smaller download and upload amounts. With the switch on, also the current speed. Long names are shortened in the middle, with the full name in a tooltip.
4. **Expanding.** Apps with more than one process can be expanded. A row stays expanded while the list updates or changes order.
5. **Numbers.** All text comes from `UsageFormatter`. Use digits of equal width, so that numbers do not shift.
6. **States.** Starting, no usage yet today, and interrupted. When interrupted, show the message above the list and keep the totals visible.
7. Read `snapshots()` only while the page is visible.

**Unit tests** for the view model, using `FakeTracker`: each state, changing units, expanded rows surviving a new order, and the subscription ending when the page closes.

**Done when** the tests pass, previews show every state in light and dark mode, the page works with VoiceOver labels and keyboard, and scrolling stays smooth with 200 rows updating every second.

### T10 Settings page

- **Status:** Done
- **Depends on:** T06, T07
- **Owns:** `Kit/Sources/TrackerUI/SettingsPage/`, `Kit/Tests/TrackerUITests/SettingsPage/`
- **Do not touch:** `Navigation/`, `MainPage/`, `Settings/`, contracts
- **Implements:** `SettingsPageView`

**Goal:** all settings on one page.

**Steps**

1. A back button returns to the main page. Escape does the same.
2. **Start at login.** Reads the real status each time the page appears and when the app becomes active. When approval is needed, explain it and offer a button that opens System Settings. If a change fails, show the error and return to the real status.
3. **Units.** Data: Automatic, MB, GB, TB. Speed: MB/s, Mbps.
4. **Theme.** Automatic, Light, Dark. It applies immediately.
5. **Export.** A save panel with a choice of CSV or JSON and a suggested name such as `network-usage-2026-12-23.csv`. Call `tracker.save()` first, then export. Show progress, prevent a second export at the same time, and then show success or the error. Cancelling the panel does nothing.
6. Show the app version at the bottom.

**Unit tests** for the view model, using fakes: each login status, a failed change, saving before exporting, a failed save or export, and no parallel exports.

**Done when** the tests pass and previews show every login status in light and dark mode.

### T11 Export

- **Status:** Done
- **Depends on:** T04
- **Owns:** `Kit/Sources/TrackerStorage/Export/`, `Kit/Tests/TrackerStorageTests/Export/`
- **Do not touch:** `Database/`, contracts
- **Implements:** `UsageExporter: UsageExporting`

**Goal:** write the whole history to a file without using much memory.

**Steps**

1. Fields, in this order: `hour_start`, `app_name`, `app_bundle_id`, `process_name`, `executable_path`, `bytes_in`, `bytes_out`.
2. `hour_start` is ISO 8601 with the local UTC offset, for example `2026-12-23T17:00:00+01:00`.
3. **CSV:** UTF-8, a header row, and quoting according to RFC 4180. Missing values are empty. Process names are outside our control, so put a `'` before text values that start with `=`, `+`, `-` or `@`, which stops spreadsheets from running them as formulas.
4. **JSON:** an object with `version` (1), `exported_at` and `records`. Missing values are `null`. Text is not changed.
5. Read from `allUsage()` and write as you go. Write to a temporary file in the same folder and replace the target only on success. Remove the temporary file after an error or cancellation.

**Unit tests:** empty history, commas, quotes, line breaks and emoji in names, formula-like names, values above 4 GB, a failure halfway that keeps the existing file, and totals in both formats equal to the store's totals. Parse the JSON with a real parser.

**Done when** the tests pass, and exporting 500,000 records adds less than 100 MB of memory. Report the measurement.

---

## Wave 3

### T12 Integration

- **Status:** Done
- **Depends on:** T02 to T11
- **Owns:** `App/`, except `App/Assets.xcassets`; `NetworkTracker.xcodeproj`. May make small fixes in `Kit/` where the modules do not fit together, listing each one in the report.

**Goal:** replace the fakes with the real modules.

**Steps**

1. Build the real modules in `AppComposition` and remove `TrackerTestSupport` from the app target.
2. Start tracking at launch, whether or not the window opens.
3. If the database cannot be opened, show the error and the file's location. Never delete or replace the file automatically.
4. Save before sleep, using the `NSWorkspace` sleep notification.
5. On quit, delay termination until `stop()` finishes, for 5 s at most. Also do this on logout and shutdown.
6. Prevent App Nap from slowing down collection, but do not keep the Mac awake.

**Done when**

- The app shows real usage, and a download appears under the right process.
- After quitting and reopening, today's totals continue.
- `nettop` ends after a normal quit and after `kill -9` of the app. Check its exact PID.
- An export contains the current hour.
- No fakes are linked into the app.

### T13 README and app icon

- **Status:** Ready for review
- **Depends on:** T08
- **Owns:** `README.md`, `App/Assets.xcassets/`, `docs/images/`

**Goal:** let a stranger understand, install and build the app.

**Steps**

1. README: in this order: 1: what the app does; 2: a screenshot; 3: requirements; 4: installation from a release, building from source; 5: where data is stored, how to export and how to uninstall, and the license.
2. Explain that the app is not notarized, and how to allow it in System Settings the first time. Check the current macOS wording. Do not tell people to turn off Gatekeeper.
3. State the limitations: usage is counted only while the app runs, local network traffic is included, totals can differ from the internet provider's, very short-lived processes may show a shortened name, and only macOS 27 has been tested.
4. State that the app sends no data anywhere.
5. Create a simple original app icon in all required sizes. Do not use Apple's symbols or logos in it.
6. Take the screenshot after T12, using sample data, so that it does not reveal the owner's apps. If T12 is not finished, leave it out and say so.

**Done when** the build instructions work from a clean copy of the repository, the icon appears in Finder, and all links work.

---

## Wave 4

### T14 Acceptance test

- **Status:** Todo
- **Depends on:** T12, T13
- **Owns:** `docs/acceptance.md`

**Goal:** prove that the finished app is accurate and light. Report problems. Do not fix them in this task.

**Steps:** use a Release build from `scripts/package.sh`. Ask the owner before installing it in `/Applications`. Record the method, date, macOS version and result of each check in `docs/acceptance.md`, without listing the owner's personal apps.

| Check                                                     | Expected                                                         |
| --------------------------------------------------------- | ---------------------------------------------------------------- |
| 100 MB download with `curl`                               | Within 5%, under `curl`                                          |
| 20 MB upload                                              | Within 5%, counted as upload                                     |
| Download in a browser                                     | Listed under the browser, not a helper                           |
| Ten very short downloads                                  | Total within 10%                                                 |
| CPU with the window closed, app plus `nettop`, 10 minutes | Under 1% on average                                              |
| CPU with the window open and live speed on                | Under 5% on average                                              |
| Memory after 8 hours                                      | No steady growth                                                 |
| `kill -9` of the app                                      | No `nettop` left after 5 s, and at most about 60 s of usage lost |
| Sleep and wake                                            | Collection continues, no false spike                             |
| Wi-Fi off and on, and a VPN if available                  | Collection continues; note whether VPN traffic is counted twice  |
| Midnight                                                  | List resets, yesterday remains in the export                     |
| Restart of the Mac                                        | Starts at login without opening the window                       |
| CSV and JSON export                                       | Both equal the database totals                                   |
| Both icon clicks, all settings, light and dark mode       | Work as described in `AGENTS.md` section 2                       |

Run the long checks alongside the others where they do not affect each other. The owner performs the sleep, restart and midnight checks, or confirms them the next day.

**Done when** every row has a result. Failed rows include steps to reproduce the problem and the task responsible.
