import Foundation
import XCTest
@testable import PureSweep

/// Scanner and cleaner tests. Everything is created, scanned and deleted inside a `TestFolder`, never in the real
/// Library: the catalog's own roots are not scanned here.
final class JunkScannerTests: XCTestCase {
    private func group(_ r: ScanResult, _ name: String) -> ScanGroup? { r.groups.first { $0.name == name } }

    // MARK: Whole folders

    func testOldFolderIsListedAsOneItem() throws {
        let t = try TestFolder()
        try t.file("app/a.txt")
        try t.file("app/sub/b.txt")
        try t.ageAllFolders()

        let r = JunkScanner.scan([JunkRoot(path: t.path)], cutoff: yesterday)
        let g = try XCTUnwrap(group(r, "app"))
        XCTAssertEqual(g.files, 2)
        XCTAssertEqual(g.found, [t.sub("app").path])
        XCTAssertGreaterThan(g.bytes, 0)
    }

    func testRecentFileKeepsItsFolderAndIsLeftOut() throws {
        let t = try TestFolder()
        try t.file("app/old.txt")
        try t.file("app/new.txt", age: 3600)
        try t.file("app/sub/x.txt")
        try t.ageAllFolders()

        let g = try XCTUnwrap(group(JunkScanner.scan([JunkRoot(path: t.path)], cutoff: yesterday), "app"))
        XCTAssertEqual(g.files, 2)
        XCTAssertEqual(Set(g.found), [t.sub("app/old.txt").path, t.sub("app/sub").path])
    }

    func testRecentlyChangedFolderIsNotTakenWhole() throws {
        let t = try TestFolder()
        try t.file("app/a.txt")
        try t.ageAllFolders()
        try t.setAge("app", 60)     // something was just added to or removed from it

        let g = try XCTUnwrap(group(JunkScanner.scan([JunkRoot(path: t.path)], cutoff: yesterday), "app"))
        XCTAssertEqual(g.found, [t.sub("app/a.txt").path])
    }

    func testWithoutAgeGuardRecentFilesCount() throws {
        let t = try TestFolder()
        try t.file("app/new.txt", age: 60)

        let g = try XCTUnwrap(group(JunkScanner.scan([JunkRoot(path: t.path)], cutoff: .distantFuture), "app"))
        XCTAssertEqual(g.files, 1)
        XCTAssertEqual(g.found, [t.sub("app").path])
    }

    func testSymbolicLinkIsNotFollowedAndKeepsFolderFromBeingWhole() throws {
        let t = try TestFolder()
        try t.file("outside/precious.txt")
        try t.file("root/app/a.txt")
        try FileManager.default.createSymbolicLink(at: t.sub("root/app/link"), withDestinationURL: t.sub("outside"))
        try t.ageAllFolders()

        let g = try XCTUnwrap(group(JunkScanner.scan([JunkRoot(path: t.sub("root").path)], cutoff: yesterday), "app"))
        XCTAssertEqual(g.files, 1)
        XCTAssertEqual(g.found, [t.sub("root/app/a.txt").path])
    }

    func testPatternListsLooseFilesOnly() throws {
        let t = try TestFolder()
        try t.file("a.log")
        try t.file("b.txt")
        try t.file("dir/c.log")
        let r = JunkScanner.scan([JunkRoot(path: t.path, pattern: "*.log", recurse: false, label: "Logs")], cutoff: yesterday)
        XCTAssertEqual(r.groups.count, 1)
        XCTAssertEqual(r.groups.first?.found, [t.sub("a.log").path])
    }

    // MARK: Skipped folders

    func testSkipListsAndApplePrefix() throws {
        let t = try TestFolder()
        for d in ["com.apple.nsurlsessiond", "com.apple.appstoreagent", "COM.APPLE.Upper", "skipme", "com.example.keep"] {
            try t.file(d + "/x.bin")
        }
        try t.ageAllFolders()
        let root = JunkRoot(path: t.path, skip: ["skipme"], skipPrefixes: ["com.apple."])
        let r = JunkScanner.scan([root], cutoff: yesterday)
        XCTAssertEqual(r.groups.map(\.name), ["com.example.keep"])
    }

    func testCatalogSkipsAppleCaches() {
        let userCaches = JunkCatalog.create().first { $0.name == "User caches" }!.roots[0]
        for name in ["com.apple.nsurlsessiond", "com.apple.appstore", "com.apple.appstoreagent", "com.apple.bird",
                     "com.apple.Safari", "CloudKit", "Google", "Homebrew"] {
            XCTAssertTrue(userCaches.skips(name), name)
        }
        XCTAssertFalse(userCaches.skips("com.spotify.client"))
        XCTAssertTrue(userCaches.perAppFolders)
    }

    func testFoldersOfRunningAppsAreSkipped() throws {
        let t = try TestFolder()
        try t.file("com.example.app/x.bin")
        try t.file("com.example.app.ShipIt/x.bin")
        try t.file("com.example.apple/x.bin")      // a different app whose ID merely starts the same way
        try t.file("Some App/x.bin")
        try t.ageAllFolders()

        let r = JunkScanner.scan([JunkRoot(path: t.path, perAppFolders: true)], cutoff: yesterday,
                                 running: ["com.example.app", "some app"])
        XCTAssertEqual(r.groups.map(\.name), ["com.example.apple"])
        XCTAssertEqual(Set(r.skippedOpen), ["com.example.app", "com.example.app.ShipIt", "Some App"])
        XCTAssertEqual(r.groups.first?.apps, ["com.example.apple"])
    }

    func testRootOwnedByRunningAppIsSkipped() throws {
        let t = try TestFolder()
        try t.file("cache/x.bin")
        try t.ageAllFolders()
        let root = JunkRoot(path: t.path, label: "Browser", apps: ["com.example.Browser"])

        let open = JunkScanner.scan([root], cutoff: yesterday, running: ["com.example.browser"])
        XCTAssertTrue(open.groups.isEmpty)
        XCTAssertEqual(open.skippedOpen, ["Browser"])

        let closed = JunkScanner.scan([root], cutoff: yesterday, running: [])
        XCTAssertEqual(closed.groups.first?.apps, ["com.example.Browser"])
    }

    func testIsOpenMatching() {
        let running: Set<String> = ["com.example.app", "spotify"]
        XCTAssertTrue(RunningApps.isOpen("com.example.app", running))
        XCTAssertTrue(RunningApps.isOpen("COM.Example.App", running))
        XCTAssertTrue(RunningApps.isOpen("com.example.app.ShipIt", running))
        XCTAssertTrue(RunningApps.isOpen("Spotify", running))
        XCTAssertFalse(RunningApps.isOpen("com.example.apple", running))
        XCTAssertFalse(RunningApps.isOpen("com.example", running))
        XCTAssertFalse(RunningApps.anyOpen([], running))
    }

    // MARK: Stop

    func testCancelledScanStopsEarly() async throws {
        let t = try TestFolder()
        for i in 0..<20 { try t.file("app\(i)/x.bin") }
        try t.ageAllFolders()
        let root = JunkRoot(path: t.path)
        let r = await Task.detached { () -> ScanResult in
            withUnsafeCurrentTask { $0?.cancel() }
            return JunkScanner.scan([root], cutoff: yesterday)
        }.value
        XCTAssertTrue(r.groups.isEmpty)
    }

    // MARK: Deleting (inside the test folder only)

    func testDeleteRemovesWholeFolderButNeverTheRoot() throws {
        let t = try TestFolder()
        try t.file("root/app/a.txt")
        try t.file("root/app/sub/b.txt")
        try t.ageAllFolders()
        let root = t.sub("root").path

        let r = JunkScanner.scan([JunkRoot(path: root)], cutoff: yesterday)
        let freed = JunkScanner.delete(r.groups.flatMap(\.found), prune: r.pruneDirs, cutoff: yesterday)
        XCTAssertGreaterThan(freed, 0)
        XCTAssertFalse(t.exists("root/app"))
        XCTAssertTrue(t.exists("root"))
    }

    func testDeleteRechecksAgeInsideAWholeFolder() throws {
        let t = try TestFolder()
        try t.file("root/app/a.txt")
        try t.file("root/app/sub/b.txt")
        try t.ageAllFolders()
        let root = t.sub("root").path
        let r = JunkScanner.scan([JunkRoot(path: root)], cutoff: yesterday)
        XCTAssertEqual(r.groups.first?.found, [t.sub("root/app").path])

        try t.file("root/app/sub/written-after-scan.txt", age: 0)    // the app wrote this after the scan
        _ = JunkScanner.delete(r.groups.flatMap(\.found), prune: r.pruneDirs, cutoff: yesterday)
        XCTAssertFalse(t.exists("root/app/a.txt"))
        XCTAssertFalse(t.exists("root/app/sub/b.txt"))
        XCTAssertTrue(t.exists("root/app/sub/written-after-scan.txt"))
    }

    func testDeleteRechecksAgeOfSingleFiles() throws {
        let t = try TestFolder()
        let f = try t.file("root/a.txt")
        let freed = JunkScanner.delete([f.path], prune: [t.sub("root").path], cutoff: yesterday)
        XCTAssertGreaterThan(freed, 0)
        XCTAssertFalse(t.exists("root/a.txt"))

        let g = try t.file("root/b.txt", age: 60)
        XCTAssertEqual(JunkScanner.delete([g.path], prune: [], cutoff: yesterday), 0)
        XCTAssertTrue(t.exists("root/b.txt"))
    }

    func testDeleteNeverFollowsALink() throws {
        let t = try TestFolder()
        try t.file("outside/precious.txt")
        try t.dir("root")
        try FileManager.default.createSymbolicLink(at: t.sub("root/link"), withDestinationURL: t.sub("outside"))
        _ = JunkScanner.delete([t.sub("root/link").path], prune: [t.sub("root").path], cutoff: .distantFuture)
        XCTAssertTrue(t.exists("outside/precious.txt"))
    }

    func testPruneOnlyTouchesFoldersThisCleanEmptied() throws {
        let t = try TestFolder()
        try t.file("root/app/deep/a.txt")
        try t.dir("root/app/deep/also-empty")
        try t.dir("root/com.apple.skipped/empty")      // skipped by the scan: must survive even though it is empty
        try t.dir("root/unticked-empty")
        try t.ageAllFolders()
        let root = t.sub("root").path

        let r = JunkScanner.scan([JunkRoot(path: root, skipPrefixes: ["com.apple."])], cutoff: yesterday)
        _ = JunkScanner.delete(r.groups.flatMap(\.found), prune: r.pruneDirs, cutoff: yesterday)
        XCTAssertFalse(t.exists("root/app"))
        XCTAssertTrue(t.exists("root/com.apple.skipped/empty"))
        XCTAssertTrue(t.exists("root/unticked-empty"))
        XCTAssertTrue(t.exists("root"))
    }
}
