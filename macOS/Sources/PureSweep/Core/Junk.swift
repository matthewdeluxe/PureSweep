import AppKit
import Foundation
import SwiftUI

/// A folder to scan. `path` may start with ~ and contain * segments (e.g. Chrome profiles).
struct JunkRoot: Sendable {
    var path: String
    var pattern = "*"              // fnmatch pattern for file names
    var recurse = true
    var label: String? = nil       // drill-down group name; nil = one group per top-level subfolder
    var skip: Set<String> = []     // top-level subfolder names owned by another category
    var skipPrefixes: [String] = [] // top-level subfolders starting with these (case-insensitive) are never touched
    var apps: Set<String> = []     // bundle IDs of the apps that own this folder: skipped while one is open
    var perAppFolders = false      // each top-level subfolder is named after its app's bundle ID: skipped while it is open

    func skips(_ item: String) -> Bool {
        let lower = item.lowercased()
        return skip.contains(item) || skipPrefixes.contains { lower.hasPrefix($0.lowercased()) }
    }
}

/// One line in a category's drill-down list: files that are kept or cleaned together.
@Observable
final class JunkGroup: Identifiable {
    let id = UUID()
    let name: String
    let location: String
    let bytes: Int64
    let files: Int
    let found: [String]
    let apps: Set<String>
    var isChecked = true

    init(_ r: ScanGroup) {
        name = r.name; location = r.location; bytes = r.bytes; files = r.files; found = r.found; apps = r.apps
    }
}

struct ScanGroup: Sendable {
    var name: String
    var location: String
    var bytes: Int64 = 0
    var files = 0
    /// Files, and folders whose whole contents were deletable at scan time (see `JunkScanner.walk`).
    var found: [String] = []
    /// Apps that own these files. The group is left alone at clean time if one of them has been opened since the scan.
    var apps: Set<String> = []
}

struct ScanResult: Sendable {
    var groups: [ScanGroup] = []
    var pruneDirs: [String] = []
    var blocked = false            // some location exists but macOS privacy protection refused to list it
    var skippedOpen: [String] = [] // folders left out because the app that owns them is open
}

/// The apps running now, as the lower-cased bundle IDs and names that cache folders are named after.
enum RunningApps {
    @MainActor
    static func current() -> Set<String> {
        var set = Set<String>()
        for a in NSWorkspace.shared.runningApplications {
            if let id = a.bundleIdentifier?.lowercased() { set.insert(id) }
            if let n = a.localizedName?.lowercased(), !n.isEmpty { set.insert(n) }
            if let u = a.bundleURL { set.insert(u.deletingPathExtension().lastPathComponent.lowercased()) }
        }
        return set
    }

    /// True when a folder named `key` belongs to a running app: an exact match, or the app's ID followed by a dot
    /// (helpers and updaters use folders like `com.example.app.ShipIt`).
    static func isOpen(_ key: String, _ running: Set<String>) -> Bool {
        let k = key.lowercased()
        if running.contains(k) { return true }
        return running.contains { k.hasPrefix($0 + ".") }
    }

    static func anyOpen(_ keys: Set<String>, _ running: Set<String>) -> Bool {
        keys.contains { isOpen($0, running) }
    }
}

@Observable
final class JunkCategory: Identifiable {
    let id = UUID()
    let name: String
    let detail: String
    let symbol: String
    let color: Color
    var ageGuard = false           // skip files modified in the last 24 hours (they may be in use)
    let roots: [JunkRoot]

    private(set) var groups: [JunkGroup] = []
    private(set) var bytes: Int64 = 0
    private(set) var files = 0
    private(set) var scanned = false
    private(set) var blocked = false
    private(set) var skippedOpen: [String] = []
    private var pruneDirs: [String] = []
    private var scanTask: Task<ScanResult, Never>?
    private var checkedWhenEmpty: Bool
    var isExpanded = false

    init(_ name: String, _ detail: String, symbol: String, color: Color, ageGuard: Bool = false, checked: Bool = true, roots: [JunkRoot]) {
        self.name = name; self.detail = detail; self.symbol = symbol; self.color = color
        self.ageGuard = ageGuard; self.roots = roots; self.checkedWhenEmpty = checked
    }

    /// true = everything, false = nothing, nil = some of the drill-down groups.
    var isChecked: Bool? {
        get {
            if groups.isEmpty { return checkedWhenEmpty }
            let n = groups.filter(\.isChecked).count
            return n == 0 ? false : n == groups.count ? true : nil
        }
        set {
            checkedWhenEmpty = newValue == true
            for g in groups { g.isChecked = checkedWhenEmpty }
        }
    }

    var selectedBytes: Int64 { groups.filter(\.isChecked).reduce(0) { $0 + $1.bytes } }
    var sizeText: String { scanned ? Util.size(bytes) : "—" }
    var detailText: String {
        !scanned ? "Not scanned" : files == 0 ? (blocked ? "Needs Full Disk Access" : "Nothing to clean")
            : files == 1 ? "1 item" : "\(files.formatted()) items"
    }

    /// Shown under the item count when folders of open apps were left out.
    var skippedText: String? {
        skippedOpen.isEmpty ? nil : skippedOpen.count == 1 ? "1 skipped: app is open" : "\(skippedOpen.count) skipped: apps are open"
    }

    private var cutoff: Date {
        ageGuard && AppSettings.shared.keepRecentTemp ? Date().addingTimeInterval(-24 * 3600) : .distantFuture
    }

    /// Scans this category. `running` comes from `RunningApps.current()`. A stopped scan keeps the previous result.
    @MainActor
    func scan(running: Set<String>) async {
        // Remember what was deselected so a rescan doesn't silently re-tick it.
        let wasOff = isChecked == false
        let off = Set(groups.filter { !$0.isChecked }.map(\.name))
        let roots = roots, cutoff = cutoff
        let task = Task.detached(priority: .userInitiated) { JunkScanner.scan(roots, cutoff: cutoff, running: running) }
        scanTask = task
        let r = await task.value
        scanTask = nil
        if task.isCancelled { return }   // partial result: don't show it
        groups = r.groups.map(JunkGroup.init)
        for g in groups where wasOff || off.contains(g.name) { g.isChecked = false }
        bytes = r.groups.reduce(0) { $0 + $1.bytes }
        files = r.groups.reduce(0) { $0 + $1.files }
        pruneDirs = r.pruneDirs
        blocked = r.blocked
        skippedOpen = r.skippedOpen
        scanned = true
    }

    /// Stops a running scan inside the current folder walk.
    @MainActor
    func stopScan() { scanTask?.cancel() }

    /// Deletes the selected results of the last scan. Returns the bytes actually freed.
    /// Groups whose app was opened after the scan are left alone.
    @MainActor
    func clean(running: Set<String>) async -> Int64 {
        let paths = groups.filter { $0.isChecked && !RunningApps.anyOpen($0.apps, running) }.flatMap(\.found)
        let prune = pruneDirs, cutoff = cutoff
        return await Task.detached(priority: .userInitiated) { JunkScanner.delete(paths, prune: prune, cutoff: cutoff) }.value
    }
}

enum JunkScanner {
    static let maxGroups = 40
    static let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
                                         .contentModificationDateKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]

    /// Lists what a clean would delete. Read-only. Checks `Task.isCancelled` for every item, so Stop works
    /// inside a large folder; a cancelled scan returns a partial result the caller should discard.
    static func scan(_ roots: [JunkRoot], cutoff: Date, running: Set<String> = []) -> ScanResult {
        var result = ScanResult()
        var byName: [String: ScanGroup] = [:]
        var order: [String] = []
        func add(_ name: String, _ location: String, _ body: (inout ScanGroup) -> Void) {
            if byName[name] == nil { byName[name] = ScanGroup(name: name, location: location); order.append(name) }
            body(&byName[name]!)
        }

        let fm = FileManager.default
        rootLoop: for r in roots {
            if RunningApps.anyOpen(r.apps, running) {
                if let l = r.label, !result.skippedOpen.contains(l) { result.skippedOpen.append(l) }
                continue
            }
            for dir in expand(r.path) {
                let items: [String]
                do { items = try fm.contentsOfDirectory(atPath: dir) }
                catch { if (error as NSError).code == NSFileReadNoPermissionError { result.blocked = true }; continue }
                if r.recurse { result.pruneDirs.append(dir) }
                for item in items where !r.skips(item) {
                    if Task.isCancelled { break rootLoop }
                    let url = URL(fileURLWithPath: dir).appendingPathComponent(item)
                    guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
                    if r.perAppFolders && RunningApps.isOpen(item, running) {
                        result.skippedOpen.append(item)
                        continue
                    }
                    if v.isDirectory == true {
                        guard r.recurse else { continue }
                        let name = r.label ?? item
                        let w = walk(url, r, cutoff)
                        add(name, r.label != nil ? dir : url.path) { g in
                            g.bytes += w.bytes
                            g.files += w.files
                            g.found += w.whole ? [url.path] : w.paths
                            g.apps.formUnion(r.apps)
                            if r.perAppFolders { g.apps.insert(item) }
                        }
                    } else if v.isRegularFile == true, matches(item, r.pattern) {
                        add(r.label ?? "Loose files", dir) { g in
                            take(url, v, cutoff, &g)
                            g.apps.formUnion(r.apps)
                        }
                    }
                }
            }
        }

        var groups = order.compactMap { byName[$0] }.filter { $0.files > 0 }.sorted { $0.bytes > $1.bytes }
        if groups.count > maxGroups {
            var rest = ScanGroup(name: "Everything else (\(groups.count - maxGroups + 1) more folders)", location: "")
            for g in groups.dropFirst(maxGroups - 1) {
                rest.bytes += g.bytes; rest.files += g.files; rest.found += g.found; rest.apps.formUnion(g.apps)
            }
            groups = Array(groups.prefix(maxGroups - 1)) + [rest]
        }
        result.groups = groups
        return result
    }

    /// What a folder walk found.
    struct Walk {
        var bytes: Int64 = 0
        var files = 0
        /// The deletable files and whole-deletable subfolders inside the folder (its direct contents when `whole`).
        var paths: [String] = []
        /// Everything in the folder is deletable, so the folder can be listed as one item instead of file by file.
        var whole = true
    }

    /// Walks a folder without following symbolic links. A folder is `whole` only when every file in it matches the
    /// pattern and is older than the cutoff, the folder itself was not changed after the cutoff, every subfolder is
    /// `whole` too, and it holds nothing but plain files and folders (a symbolic link, socket or unreadable subfolder
    /// keeps it from being taken whole). Deletion re-checks every file's age (`deleteTree`).
    static func walk(_ dir: URL, _ r: JunkRoot, _ cutoff: Date) -> Walk {
        var w = Walk()
        guard !Task.isCancelled,
              let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [])
        else { w.whole = false; return w }
        if r.pattern != "*" { w.whole = false }
        if let m = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, m > cutoff { w.whole = false }
        for url in items {
            if Task.isCancelled { w.whole = false; break }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { w.whole = false; continue }
            if v.isDirectory == true {
                let sub = walk(url, r, cutoff)
                w.bytes += sub.bytes
                w.files += sub.files
                if sub.whole { w.paths.append(url.path) } else { w.paths += sub.paths; w.whole = false }
            } else if v.isRegularFile == true, matches(url.lastPathComponent, r.pattern),
                      (v.contentModificationDate ?? .distantPast) <= cutoff {
                w.bytes += Util.allocatedSize(v)
                w.files += 1
                w.paths.append(url.path)
            } else {
                w.whole = false
            }
        }
        return w
    }

    private static func take(_ url: URL, _ v: URLResourceValues, _ cutoff: Date, _ g: inout ScanGroup) {
        if let m = v.contentModificationDate, m > cutoff { return }
        g.bytes += Util.allocatedSize(v)
        g.files += 1
        g.found.append(url.path)
    }

    static func delete(_ paths: [String], prune: [String], cutoff: Date) -> Int64 {
        var freed: Int64 = 0
        var emptied = Set<String>()     // folders this clean deleted from, and their parents
        let fm = FileManager.default
        for p in paths {
            let url = URL(fileURLWithPath: p)
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
            if v.isDirectory == true {
                freed += deleteTree(url, cutoff)
            } else if v.isRegularFile == true {
                // Re-apply the age guard now: a file may have been written to since the scan.
                if let m = v.contentModificationDate, m > cutoff { continue }
                do { try fm.removeItem(at: url); freed += Util.allocatedSize(v) } catch { continue /* in use or protected: leave it */ }
            } else {
                continue
            }
            var dir = (p as NSString).deletingLastPathComponent
            while dir.count > 1, emptied.insert(dir).inserted { dir = (dir as NSString).deletingLastPathComponent }
        }
        pruneEmpty(prune, emptied)
        return freed
    }

    /// Empties a folder the scan found wholly deletable, file by file, re-checking each file's age, then removes the
    /// folders it emptied. Files written since the scan stay, and so do the folders that hold them. Symbolic links and
    /// other special files are never removed or followed.
    static func deleteTree(_ dir: URL, _ cutoff: Date) -> Int64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: []) else { return 0 }
        var freed: Int64 = 0
        for url in items {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
            if v.isDirectory == true {
                freed += deleteTree(url, cutoff)
            } else if v.isRegularFile == true, (v.contentModificationDate ?? .distantPast) <= cutoff {
                if (try? fm.removeItem(at: url)) != nil { freed += Util.allocatedSize(v) }
            }
        }
        if let rest = try? fm.contentsOfDirectory(atPath: dir.path), rest.allSatisfy({ $0 == ".DS_Store" }) {
            try? fm.removeItem(at: dir)
        }
        return freed
    }

    /// Removes the folders this clean emptied, deepest first, as long as they sit below one of the scan roots
    /// (a root itself is never removed). Only folders the clean deleted from are considered, so skipped, unticked and
    /// open apps' folders are never touched, even when they are empty.
    static func pruneEmpty(_ roots: [String], _ emptied: Set<String>) {
        let fm = FileManager.default
        let candidates = emptied.filter { d in roots.contains { d.hasPrefix($0 + "/") } }
            .sorted { $0.split(separator: "/").count > $1.split(separator: "/").count }
        for d in candidates {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: d, isDirectory: &isDir), isDir.boolValue,
                  (try? fm.destinationOfSymbolicLink(atPath: d)) == nil,
                  let rest = try? fm.contentsOfDirectory(atPath: d), rest.allSatisfy({ $0 == ".DS_Store" }) else { continue }
            try? fm.removeItem(atPath: d)
        }
    }

    static func matches(_ name: String, _ pattern: String) -> Bool {
        pattern == "*" || fnmatch(pattern, name, 0) == 0
    }

    /// Expands ~ and * directory segments into the folders that exist.
    static func expand(_ pattern: String) -> [String] {
        let full = Util.expand(pattern)
        var cur = ["/"]
        for part in full.split(separator: "/").map(String.init) {
            var next: [String] = []
            for d in cur {
                if part.contains("*") {
                    let kids = (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []
                    for k in kids where fnmatch(part, k, 0) == 0 {
                        let p = (d as NSString).appendingPathComponent(k)
                        var isDir: ObjCBool = false
                        if FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue { next.append(p) }
                    }
                } else {
                    let p = (d as NSString).appendingPathComponent(part)
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue { next.append(p) }
                }
            }
            cur = next
        }
        return cur
    }
}

enum JunkCatalog {
    static func create() -> [JunkCategory] {
        // Chromium browsers keep their HTTP cache under ~/Library/Caches and the rest under Application Support.
        // Each browser is skipped while it is open: it may be reading or writing its cache.
        var browserRoots = [
            JunkRoot(path: "~/Library/Caches/com.apple.Safari", label: "Safari", apps: ["com.apple.Safari"]),
            JunkRoot(path: "~/Library/Caches/Firefox/Profiles/*/cache2", label: "Firefox", apps: ["org.mozilla.firefox"]),
        ]
        for (dir, name, id) in [("Google/Chrome", "Google Chrome", "com.google.Chrome"), ("Microsoft Edge", "Microsoft Edge", "com.microsoft.edgemac"),
                                ("BraveSoftware/Brave-Browser", "Brave", "com.brave.Browser"), ("Arc/User Data", "Arc", "company.thebrowser.Browser")] {
            browserRoots.append(JunkRoot(path: "~/Library/Caches/\(dir)", label: name, apps: [id]))
            for c in ["Code Cache", "GPUCache", "Service Worker/CacheStorage", "DawnGraphiteCache", "DawnWebGPUCache"] {
                browserRoots.append(JunkRoot(path: "~/Library/Application Support/\(dir)/*/\(c)", label: name, apps: [id]))
            }
        }

        let devRoots = [
            JunkRoot(path: "~/Library/Developer/Xcode/DerivedData", label: "Xcode DerivedData", apps: ["com.apple.dt.Xcode"]),
            JunkRoot(path: "~/Library/Developer/Xcode/iOS DeviceSupport", label: "iOS device support files", apps: ["com.apple.dt.Xcode"]),
            JunkRoot(path: "~/Library/Developer/Xcode/watchOS DeviceSupport", label: "watchOS device support files", apps: ["com.apple.dt.Xcode"]),
            JunkRoot(path: "~/Library/Developer/CoreSimulator/Caches", label: "Simulator caches",
                     apps: ["com.apple.dt.Xcode", "com.apple.iphonesimulator"]),
            JunkRoot(path: "~/Library/Caches/Homebrew", label: "Homebrew downloads"),
            JunkRoot(path: "~/Library/Caches/pip", label: "pip"),
            JunkRoot(path: "~/Library/Caches/Yarn", label: "Yarn"),
            JunkRoot(path: "~/.npm/_cacache", label: "npm"),
        ]

        // Folders in ~/Library/Caches that another category handles, or that are not safe to empty.
        let cacheSkip: Set<String> = [
            "Google", "Microsoft Edge", "BraveSoftware", "Arc", "Firefox",   // Browser caches
            "Homebrew", "pip", "Yarn",                                       // Developer caches
            // Apple data without a com.apple. prefix: iCloud/CloudKit sync state, Family Sharing, Maps tiles, Wallet.
            "CloudKit", "FamilyCircle", "GeoServices", "PassKit",
            Bundle.main.bundleIdentifier ?? "com.puresweep.mac",
        ]
        // Every com.apple.* folder is skipped. Most belong to system daemons that manage and purge them themselves
        // (macOS frees cache space on its own when the disk runs low), and several hold work in progress rather than
        // throwaway data: com.apple.nsurlsessiond holds background downloads still running, the App Store's
        // (com.apple.appstore, com.apple.appstoreagent, com.apple.commerce) hold update downloads, com.apple.bird is
        // iCloud Drive and com.apple.akd is Apple Account sign-in. The space they hold is rarely worth the risk.
        // Safari's cache (com.apple.Safari) is cleaned by Browser caches instead.
        let cachePrefixSkip = ["com.apple."]

        return [
            JunkCategory("User caches", "Data apps keep to load faster. They rebuild what they need. Apps that are open and macOS's own caches are skipped.",
                         symbol: "archivebox", color: .orange, ageGuard: true,
                         roots: [JunkRoot(path: "~/Library/Caches", skip: cacheSkip, skipPrefixes: cachePrefixSkip, perAppFolders: true)]),
            JunkCategory("Temporary files", "Leftovers apps wrote to your temporary folder.",
                         symbol: "clock.arrow.circlepath", color: .blue, ageGuard: true,
                         roots: [JunkRoot(path: NSTemporaryDirectory(), perAppFolders: true)]),
            JunkCategory("Browser caches", "Cached pages, scripts and images from Safari, Chrome, Edge, Brave, Arc and Firefox. History, cookies and logins are not touched.",
                         symbol: "globe", color: .green, roots: browserRoots),   // a browser that is open is skipped
            JunkCategory("App logs", "Log files apps keep in your Library folder.",
                         symbol: "doc.text", color: .gray, ageGuard: true,
                         roots: [JunkRoot(path: "~/Library/Logs", skip: ["DiagnosticReports"])]),
            JunkCategory("Crash reports", "Reports from apps that crashed or hung.",
                         symbol: "exclamationmark.triangle", color: .red,
                         roots: [JunkRoot(path: "~/Library/Logs/DiagnosticReports", label: "Crash and hang reports")]),
            JunkCategory("Developer caches", "Xcode build data, device support files, simulator caches and package-manager downloads. Tools re-create them when needed.",
                         symbol: "hammer", color: .purple, roots: devRoots),
            JunkCategory("Trash", "Files you have already moved to the Trash.",
                         symbol: "trash", color: .pink, checked: false,   // off by default: it is the safety net for deleted files
                         roots: [JunkRoot(path: "~/.Trash")]),
        ]
    }
}
