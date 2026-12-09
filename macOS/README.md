# PureSweep for macOS

A native SwiftUI version of PureSweep for macOS 14 (Sonoma) and later. It does the same jobs as the Windows app, mapped to how macOS works, in a dark full-window style with a gradient that changes per section and one big round action button per page.

> **Status: early release (1.1).** Scanning is read-only and safe. Cleaning, shredding, uninstalling, snapshot deletion, the Maintenance tasks and the login-item switches change real things and have had limited real-world testing. Try them on throwaway data first.

## Features

| Page | What it does | Windows counterpart |
| --- | --- | --- |
| **Home** | Live disk, memory and CPU gauges, Smart Scan, cleaning history, and shortcuts to each tool. | Home |
| **Cleanup** | Scans seven categories of junk, lets you open each one to keep or clean individual folders, then deletes what you ticked. | Cleanup |
| **Snapshots** | Lists Time Machine local snapshots, shows purgeable space, and deletes snapshots (macOS password prompt if needed). | Hibernation |
| **Uninstaller** | Lists apps in /Applications and ~/Applications with size and version. Uninstalling quits the app, then moves it **and its leftover support files** in ~/Library to the Trash, so it can be undone. | Uninstaller |
| **Login Items** | Lists launch agents (yours and all users') and, optionally, system daemons. Switches use `launchctl disable/enable`: nothing is deleted. Links to System Settings for login items macOS manages itself. | Startup |
| **Large Files** | Finds the biggest files in your home folder (50 MB to 1 GB and up). Show in Finder or move to the Trash. | (new) |
| **Maintenance** | One-click resets for system caches: DNS, Quick Look previews, fonts, the "Open With" menu (Launch Services) and the Spotlight index. DNS and Spotlight ask for your password. | Maintenance |
| **Shredder** | Overwrites files or folders with random data (1, 3 or 7 passes) before deleting them. Shows whether FileVault is on. | Shredder |
| **Settings** (⌘,) | Keep recent files, menu bar extra, open at login, Full Disk Access status, appearance of Settings and the menu bar. | Settings |

Mac-only extras: a **menu bar extra** with live disk, memory and CPU meters and a Smart Scan button (closing the window keeps PureSweep running there), **Open at login** through `SMAppService`, keyboard shortcuts (⌘1–⌘8 for the pages, ⇧⌘R for Smart Scan), and drag-and-drop onto the Shredder.

### What Cleanup looks for

User caches (`~/Library/Caches`), temporary files (`$TMPDIR`), browser caches (Safari, Chrome, Edge, Brave, Arc, Firefox), app logs (`~/Library/Logs`), crash and hang reports, developer caches (Xcode DerivedData and device support files, simulator caches, Homebrew, pip, Yarn and npm downloads) and the Trash.

Only your own account's files are touched. There are no system-wide categories, because deleting from `/Library` or `/private/var` needs root and is rarely worth it.

## Safety

- **Scanning never deletes anything.** Cleaning asks for confirmation and names the categories it will empty.
- **Recent files are kept.** Caches, temporary files and logs changed in the last 24 hours are skipped (apps may still be using them) unless you turn that off. The check is repeated at the moment of deletion.
- **The Trash is not ticked by default**, since it is the safety net for deleted files.
- **Browser caches only.** History, cookies and saved logins are not touched.
- **macOS's own caches are always skipped.** Every `com.apple.*` folder in `~/Library/Caches` and a few other Apple ones (CloudKit, Family Sharing, Maps, Wallet) are left alone. They hold work in progress such as background and App Store downloads, iCloud sync and sign-in state, and macOS trims them itself when space runs low.
- **Apps that are open are skipped.** A cache or temporary folder named after a running app, and a browser's cache while that browser is open, are left out of the scan, and checked again just before cleaning. Quit the app and scan again to include it.
- **Stop works at once.** Stopping a scan interrupts the folder being walked, not just the next category.
- **Uninstalling moves to the Trash**, never deletes. Leftovers are matched only by the app's exact bundle identifier or exact name, and you can untick any of them. Apple's own apps are not listed.
- **Shredder refuses dangerous targets:** volume roots, anything in `/System`, `/usr`, `/bin`, `/sbin` or `/Library`, your home folder and its standard folders (Desktop, Documents, …), and any folder that contains one of those. Symbolic links are removed, never followed.
- **Shredding is not a guarantee on a Mac.** Macs use solid-state disks, and APFS, Time Machine local snapshots and iCloud can keep other copies of the data. FileVault is the dependable protection, and the Shredder page says whether it is on.

### Full Disk Access

macOS privacy protection blocks reading the Trash and Safari's cache. Those categories show a **Full Disk Access** badge until you allow PureSweep in System Settings → Privacy & Security → Full Disk Access. Everything else works without it. Large Files may make macOS ask once for access to Desktop, Documents and Downloads.

## Build

Needs Xcode 15 or later (or its command line tools). There is no Xcode project: it is a plain Swift package.

```bash
./macOS/build.sh            # universal app (Apple silicon + Intel)
./macOS/build.sh --native   # this Mac's architecture only, faster
```

Output (git-ignored): `macOS/dist/PureSweep.app` and `macOS/dist/PureSweep.dmg`, a disk image that opens as a styled window: a background with an arrow from PureSweep to Applications, and the "How to open" note below.

The window layout is a saved Finder file, `Resources/dmg-layout.DS_Store`, which every build copies in. The background picture is drawn by `tools/make-dmg-background.swift`. If you change the layout, run `./macOS/build.sh`, then `./macOS/tools/make-dmg-layout.sh` to save a new layout file (it scripts Finder, which asks once for permission), then build again. Keep the sizes and positions in the two tools in step.

The build is signed with the free "PureSweep Self-Signed" certificate when it is in your keychain (see below), otherwise ad-hoc. Either way a copy downloaded from the internet is blocked by Gatekeeper. On macOS 15 and later the user has to try to open it, then go to System Settings → Privacy & Security and click **Open Anyway**. To avoid that, publish a notarized build (below).

The app is not sandboxed (a cleaner has to reach other apps' caches), so it can't go on the Mac App Store as it is. Distribution is a direct download.

## Sharing without a developer account

The default build is all you need to give PureSweep to someone: send them `macOS/dist/PureSweep.dmg` (AirDrop, Messages, email, a file link or a GitHub release). It runs on Apple silicon and Intel Macs with macOS 14 or later. Don't send a `--native` build, which only runs on the architecture it was built on.

Because it isn't notarized, the recipient approves it once: open it, click **Done** at the warning, then System Settings → Privacy & Security → **Open Anyway**. The DMG includes `How to open PureSweep.txt` with these steps. Only send it to people who trust you, since they are skipping Apple's check.

### Signing without a developer account

macOS remembers permissions (Full Disk Access, access to Desktop, Documents and Downloads, and permission to ask Finder to delete apps) by the app's signature. An ad-hoc signature changes with every build, so after each update users would have to grant them all again. A self-made certificate keeps the signature's identity the same from version to version. It's free and doesn't involve Apple.

One-time setup, on the Mac you build releases on:

```bash
./macOS/tools/make-signing-cert.sh
```

It adds a "PureSweep Self-Signed" certificate (valid 10 years) to your login keychain, and `build.sh` then uses it automatically. Check a build with `codesign -d -r- macOS/dist/PureSweep.app`: it should say `certificate leaf`, not `cdhash`.

**Back it up.** In Keychain Access, open My Certificates, right-click "PureSweep Self-Signed", choose Export and save the `.p12` somewhere safe (never in this repository). On a new Mac, double-click the backup to import it. Never run `make-signing-cert.sh` again once the certificate exists: every release has to use the same one. A second certificate gives the app a new identity, and every user has to grant its permissions again.

It does not remove the Gatekeeper step: that needs notarization (below).

## Release (optional: notarized, needs a paid Apple Developer account)

One-time setup:

1. Join the [Apple Developer Program](https://developer.apple.com/programs/) (US$99 a year).
2. In Xcode → Settings → Accounts → Manage Certificates, create a **Developer ID Application** certificate. Check it with `security find-identity -v -p codesigning`.
3. Create an [app-specific password](https://account.apple.com) for your Apple Account, then store notarization credentials in the keychain:

   ```bash
   xcrun notarytool store-credentials puresweep --apple-id you@example.com --team-id TEAMID
   ```

Each release:

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Build, sign, notarize and staple:

   ```bash
   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=puresweep ./macOS/build.sh
   ```

   The last line should say `accepted` and `source=Notarized Developer ID`.
3. Upload `macOS/dist/PureSweep.dmg` to a GitHub release (for example `gh release create v1.0 macOS/dist/PureSweep.dmg`).

Users download the DMG, open it and drag PureSweep to Applications. The first launch shows only the normal "downloaded from the internet" confirmation.

For development, `swift build` and run `.build/debug/PureSweep`, or open `macOS/Package.swift` in Xcode. `swift test` runs the unit tests (Shredder protection, the junk scanner and cleaner, Login Items parsing); they only create and delete files inside their own temporary folders.

## Layout

```
macOS/
  Package.swift
  build.sh                 app bundle, icon, signing and DMG
  tools/make-signing-cert.sh  creates the free self-signed certificate build.sh uses
  tools/make-dmg-background.swift  draws the DMG window background
  tools/make-dmg-layout.sh    saves Resources/dmg-layout.DS_Store, the DMG window layout
  Resources/Info.plist     bundle metadata and privacy prompt texts
  Resources/AppIcon.icns   generated by tools/make-icon.swift if missing
  Sources/PureSweep/
    PureSweepApp.swift     scenes (window, Settings, menu bar extra), window shell and sidebar
    Core/                  logic with no UI: Junk, CleanupModel, Apps, LoginItems, Snapshots, LargeFiles, Maintenance, Shredder, Stats, Util
    Views/                 one view per page, plus Components (theme, glass cards, big button, gauges)
```

Settings and cleaning history are kept in `~/Library/Preferences/com.puresweep.mac.plist`.
