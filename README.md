<img src="docs/images/app-icon.svg" alt="" width="128" height="128">

# Network Tracker

Network Tracker is a macOS menu bar app that shows how much network data each app has used today.

- See today's total, downloads and uploads, for the whole Mac and for each app.
- Expand an app to see which of its processes used the data.
- Turn on live speed to find out what is using the network right now.
- Keep the history for as long as you like, and export it as CSV or JSON.

**Your data stays on your Mac.** The app sends no data anywhere and makes no network requests of its own. It reads the traffic counters of `nettop`, a tool included in macOS. It sees how much data each process uses, not what the data contains.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/main-dark.png">
  <img src="docs/images/main-light.png" alt="The main window: today's total and current speed at the top, and below them a list of apps with their downloads, uploads and speed." width="420">
</picture>

*The screenshot shows sample data.*

## Requirements

- macOS 26 or later
- A Mac with Apple silicon or an Intel processor

To build the app yourself, you also need Xcode 26 or later.

## Installation

### From a release

1. Download `NetworkTracker-<version>.zip` from the [latest release](https://github.com/macolmenerori/mac-network-tracker/releases/latest).
2. Optional: check the download. Save the `.sha256` file from the same release next to the zip, then run this command in that folder. It should print `OK`.

   ```sh
   shasum -a 256 -c NetworkTracker-*.zip.sha256
   ```

3. Double-click the zip, unless your browser has already unpacked it.
4. Move `NetworkTracker` to the Applications folder.
5. Open it, and allow it as described below.

### Opening it for the first time

The app is not notarized, which means that Apple has not checked it. macOS therefore blocks it the first time:

1. Open the app. macOS shows **“NetworkTracker” Not Opened**, because Apple could not verify that it is free of malware. Click **Done**, not **Move to Trash**.
2. Open **System Settings > Privacy & Security** and scroll down to **Security**.
3. Next to **“NetworkTracker” was blocked to protect your Mac**, click **Open Anyway**.
4. macOS asks again. Click **Open Anyway**, not **Move to Trash**.
5. Confirm with Touch ID, or with an administrator's name and password.

The button in System Settings appears only for about an hour after you tried to open the app. If it is missing, open the app again. You need to do this only once for each version that you download. Apple describes the same steps in [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/mh40616/mac).

Do this only if you downloaded the app from this repository. If you prefer not to, build it from source instead.

### From source

```sh
git clone https://github.com/macolmenerori/mac-network-tracker.git
cd mac-network-tracker
scripts/package.sh
open dist
```

The script makes a release build and saves it as a zip in the `dist` folder. Double-click the zip and move `NetworkTracker` to the Applications folder. macOS does not block an app that you built yourself.

To work on the code, see [AGENTS.md](AGENTS.md) for the architecture and for the commands that run the tests and make a debug build.

## Using the app

The app has an icon in the menu bar and none in the Dock.

- **Click** the icon for a menu that opens the app or its settings, or quits it.
- **Right-click** or Control-click the icon to open the main window directly.

Closing the window does not stop the tracking. Only **Quit app** does.

The app starts at login once you have opened it from the Applications folder. You can turn this off in the settings, where you can also choose the units and the theme.

## Where your data is stored

The history is a SQLite database on your Mac:

```
~/Library/Application Support/io.github.macolmenerori.NetworkTracker/usage.sqlite
```

It has one record per process and hour, with the name and location of the process and the bytes that it downloaded and uploaded. The app never deletes old records.

## Exporting the history

1. Open the settings and click **Export…** next to **Export all metrics**.
2. Choose CSV or JSON, and where to save the file.

The export contains the whole history. Amounts are always in bytes, whatever units you chose in the settings.

## Uninstalling

1. In the app's settings, turn off **Start at login**.
2. Click the menu bar icon and choose **Quit app**.
3. Move `NetworkTracker` from the Applications folder to the Trash.

This keeps your history, in case you install the app again. To delete it too, first export anything that you want to keep, because this cannot be undone:

1. In Finder, choose **Go > Go to Folder**, enter `~/Library/Application Support`, and move the `io.github.macolmenerori.NetworkTracker` folder to the Trash.
2. To delete the settings, run this command in Terminal:

   ```sh
   defaults delete io.github.macolmenerori.NetworkTracker
   ```

## Limitations

- Usage is counted only while the app is running.
- Traffic on your local network is included, for example copies to a file server or backups to a network drive.
- For this and other reasons, the totals can differ from those of your internet provider.
- A process that runs only for a moment may appear under a shortened name.
- The app has been tested only on macOS 27.

## License

[MIT](LICENSE)
