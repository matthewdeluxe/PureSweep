# PureSweep

A free, open-source cleaner for Windows and macOS. This file covers the Windows app first (WPF on .NET
Framework 4.8.1, using ModernWpf 0.9.6, the WPF port of the WinUI 2 controls; full-trust desktop app, not UWP),
then the macOS app in `macOS/` (see below). Both share one original look.

Ground rules from the owner:
- Keep it free: no paid Apple Developer account, no notarization.
- Don't name, imitate or borrow from commercial cleaners (MacPaw's CleanMyMac / CleanMyPC included): no
  product names, styling cues or artwork.
- Never publish screenshots that show the owner's installed apps.
- Destructive features (clean, uninstall, shred, snapshot delete, Maintenance commands) are only tested on
  throwaway data.
- Commit, push, merge and release only when the owner asks. Work on branches and open PRs.

The PR #2 Windows app (dark restyle, Maintenance page) was built with `build.ps1` and run on the owner's
Windows PC on 2026-12-09: every page loads and a Cleanup scan works. Nothing destructive was pressed.
The first Windows installer is the GitHub pre-release `windows-v1.1` (Mac releases use `v*` tags).

## Build

```powershell
.\PureSweep\build.ps1
```

Needs Visual Studio 2022 or the VS Build Tools (MSBuild + Roslyn) and the .NET Framework 4.8.1
targeting pack. There is no .NET SDK, NuGet restore or WiX involved:

- `PureSweep.csproj` is a classic (non-SDK) project. ModernWpf is referenced as two DLLs checked
  in under `PureSweep/lib/`.
- Output: `PureSweep/bin/PureSweep.exe`, `PureSweep/dist/PureSweep.msi`,
  `PureSweep/dist/PureSweepSetup.exe`. `bin`, `obj` and `dist` are git-ignored.
- `tools/make-msi.ps1` builds the MSI with the Windows Installer COM API and `makecab.exe`.
  Each build gets a new ProductCode; the fixed UpgradeCode makes it replace any installed version.
- The MSI has its own minimal UI (Dialog/Control tables in `make-msi.ps1`): a progress dialog,
  a finish dialog with a "Launch PureSweep" checkbox (`LAUNCHAPP`, custom action `LaunchApp`),
  and an error dialog. Text there can't contain apostrophes because of the SQL quoting.
- `tools/make-icon.ps1` regenerates `app.ico` (only runs if the icon is missing).
- No Windows PC? `dotnet build PureSweep/tools/compile-check` compiles the same C# and XAML on macOS or
  Linux (SDK-style project, net481, `EnableWindowsTargeting`). It catches code and most XAML errors, not
  missing `StaticResource` keys or anything else that only fails at runtime.

- CI: `.github/workflows/windows-build.yml` runs `build.ps1` on `windows-latest` for pushes to `main` and
  `feature/**` and for PRs touching `PureSweep/`, and uploads the MSI and setup exe as a 30-day artifact. It never
  publishes a release.
- Windows release (only when the owner asks): bump the version in `App.xaml.cs` and `Setup/Setup.cs`
  (`AssemblyVersion`) and the `$Version` default in `tools/make-msi.ps1`, build, test the MSI on Windows, then attach it to a GitHub
  pre-release tagged `windows-vX.Y` as `PureSweep-X.Y-Windows.msi`. Mac releases use plain `vX.Y` tags.

Prefer the MSI for deployment. The owner's antivirus deleted `PureSweepSetup.exe` (an unsigned
exe that unpacks other exes). Nothing is code-signed.

## Layout

- `Core/` - logic with no UI: `Junk.cs` (scan/clean categories and drill-down groups),
  `Apps.cs` (installed programs), `Startup.cs` (sign-in items via the StartupApproved registry
  flags Task Manager uses), `Shredder.cs`, `Maintenance.cs` (cache-reset commands), `Util.cs` (helpers and `AppSettings`).
- `Controls/` - `Hero` (page header), `Emblem` (glowing start-screen circle, optional spinning arc) and
  `RingGauge` (dashboard dial, also the progress ring around Cleanup's button).
- `Pages/` - one UserControl per sidebar item: Home, Cleanup, Uninstaller, Startup, Hibernation,
  Maintenance, Shredder, Settings. `MainWindow` builds a custom sidebar (RadioButtons, style `NavItem`) from its
  `Pages` table and caches each page instance.
- `Setup/` - the single-file exe installer (embeds the app as resources).
- `App.xaml` - shared styles: `Card` (glass panel), `Push3D` / `Push3DAccent` / `Push3DHero` /
  `Push3DDanger` (frosted pill buttons; the old names were kept), `RoundPush3D` (the big glowing round
  action), `Link`, `TileButton`, `NavItem` / `NavSection`, and the `Hero` and `Emblem` templates.

## Look

Same as the macOS app: always dark (`AppSettings.Apply`), a full-window gradient per page that animates
on page change, and the page's bright accent pushed into `ThemeManager.Current.AccentColor`, so
anything using `SystemAccentColor` follows the page. Colours live in `MainWindow.Pages` and match
`macOS/Sources/PureSweep/Views/Components.swift`. The title bar is extended into the view
(`ui:TitleBar.ExtendViewIntoTitleBar`), so page content starts 32px down. Cleanup has four screens
(start, working, results, cleaned) switched by `CleanupPage.UpdateMode()`. The old theme and accent
settings are still read and written but no longer used.

## Behaviour worth knowing

- Runs as the invoking user. System locations (Windows temp, Update cache, Windows logs) only
  clean after "Restart as administrator". Hibernation toggles through an elevated `powercfg`.
- Installs per-user to `%LocalAppData%\Programs\PureSweep`; settings and cleaning history live in
  `%AppData%\PureSweep\settings.txt`.
- Temp and log categories skip files changed in the last 24 hours unless the setting is off.
- There is deliberately no registry cleaner.

## Gotchas found the hard way

- ModernWpf 0.9.6 has no `InfoBar`; banners are plain `Border`s.
- Don't put `x:Name`d elements inside a UserControl used as a container (XAML error MC3093).
  `Hero` is a `ContentControl` subclass for that reason.
- Brushes that use `DynamicResource` colours must be declared inline on an element or inside a
  template, not as shared resources, or they won't follow accent/theme changes.
- In `make-msi.ps1`, arguments passed to COM via `InvokeMember` must be unwrapped from PSObject
  or the call fails with a type mismatch.

## Testing

No automated tests. Before the PR #2 changes, verification was by launching the app and screenshotting
each page in light and dark themes, plus silent MSI install / upgrade / uninstall (`msiexec /i|/x ... /qn`).
Never exercised: pressing Clean, uninstalling a real program, shredding, toggling hibernation,
and the interactive setup window. Scanning is read-only and safe to run; cleaning and shredding
delete real files, so test those against throwaway data.

The dark look and the Maintenance page were written on a Mac and first run on Windows on 2026-12-09 (all pages
load, scans only). Check every page on Windows before each release.
Admin-only Cleanup categories (`NeedsAdmin`) start unticked unless the app is elevated, so the total
only counts what can actually be cleaned.

## macOS version (`macOS/`)

Native SwiftUI app, macOS 14+, plain SwiftPM package (no .xcodeproj). `macOS/build.sh` builds a
universal release, wraps it into `dist/PureSweep.app` (Info.plist from `Resources/`, icon from
`tools/make-icon.swift`), signs and makes `dist/PureSweep.dmg`. Signing: `SIGN_IDENTITY` if set, else the "PureSweep Self-Signed"
certificate from the keychain (`tools/make-signing-cert.sh`; keeps TCC permissions across versions because
the designated requirement is the certificate, not the cdhash), else ad-hoc with a warning. Releases from 1.2 on
must use that same certificate; 1.0 and the first 1.1 upload were ad-hoc.
Certificate rules: one certificate for all releases. Never run `make-signing-cert.sh` to make a second one (it
changes the app's identity and resets users' permissions), never commit the `.p12` or any key, and keep the
owner's exported `.p12` backup outside the repo. No paid Apple Developer account and no notarization: releases
are self-signed and users approve them once with Open Anyway. The Developer ID / `NOTARY_PROFILE` path in
`build.sh` exists but is not used.
Release: bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, run `build.sh`,
check `codesign -d -r- dist/PureSweep.app` says `certificate leaf`, then attach `dist/PureSweep.dmg` to a
GitHub release. Only when the owner asks.
DMG window: background drawn by `tools/make-dmg-background.swift` at build time; layout (window size, icon
positions, background reference) is the checked-in `Resources/dmg-layout.DS_Store`, regenerated with
`tools/make-dmg-layout.sh` only when the layout changes. Don't script Finder from build.sh: Finder often
drops the background picture (it also remembers layouts per image file name), which wasted a lot of time.
`macOS/README.md` has the user-facing details.

- Page mapping: Hibernation → Snapshots (Time Machine local snapshots via `tmutil`), Startup →
  Login Items (launch agents/daemons toggled with `launchctl disable/enable`, never deleted),
  Settings → the standard Settings scene (⌘,). New: Large Files, menu bar extra, open at login.
- Maintenance (both platforms) runs fixed commands from `MaintenanceTask.all` / `MaintenanceTask.All`, never
  file deletion by PureSweep itself. Deliberately left out: RAM "cleaning" (`purge`), Prefetch and registry cleaning.
  Windows runs admin tasks through a `runas` process (UAC) unless already elevated. Only the Mac Quick Look reset has
  been run; the other commands are untested from the app.
- Admin actions go through `Util.runAsAdmin` (osascript `with administrator privileges`), the
  macOS counterpart of UAC. Snapshot deletion, system daemons and the DNS and Spotlight resets need it.
- Not sandboxed. The Trash and Safari's cache need Full Disk Access; `JunkScanner` marks a
  category `blocked` when listing a root fails with a permission error, and the UI shows a badge.
- Uninstall moves the app and its leftovers to the Trash (`Trash.move`), falling back to Finder
  via AppleScript for root-owned apps, which shows Finder's own password prompt.
- Look (shared with Windows): the main window is always dark, with a per-page gradient (`AppModel.Page.palette`/`accent`
  in `Views/Components.swift`), glass cards, `BigActionButton`, `HeroEmblem`. The window is
  styled through `WindowStyler` (transparent title bar).
- Debug builds: `PURESWEEP_SNAPSHOT=<dir> .build/debug/PureSweep` renders every page to PNG
  (runs a real, read-only Cleanup scan) and quits. Use it to check layouts without
  screen-recording permission.
- Never exercised on macOS either: Clean, Uninstall, Shred, snapshot deletion, login-item
  switches, open at login.
- Unit tests: `cd macOS && swift test` (XCTest, `Tests/PureSweepTests`, `@testable import` of the executable
  target). They cover `Shredder.isProtected`, `JunkScanner` scan/delete and `LoginItem` parsing, and only touch
  their own temporary folders. Never add a test that calls `Shredder.shred` or cleans a real location. SwiftUI
  doesn't build on Linux, so cloud sessions can't run them.
- Cleanup rules (`Core/Junk.swift`): every `com.apple.*` folder in `~/Library/Caches` is skipped (`skipPrefixes`);
  folders named after a running app (`perAppFolders`, matched by bundle ID or name via `RunningApps`) and roots owned
  by a running app (`apps`) are skipped at scan time and re-checked at clean time. A folder whose contents are all
  deletable is listed as one path (`JunkScanner.walk`); `deleteTree` still re-checks every file's age when cleaning,
  never follows links, and `pruneEmpty` only removes folders the clean itself emptied. Stop cancels the category's
  scan task; the scanner checks `Task.isCancelled` per item.
