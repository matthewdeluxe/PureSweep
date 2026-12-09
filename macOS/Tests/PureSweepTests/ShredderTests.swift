import Foundation
import XCTest
@testable import PureSweep

/// Only `isProtected` is tested. Nothing here calls `Shredder.shred`: if protection ever broke, a test that shreds a
/// protected path would destroy real data.
final class ShredderProtectionTests: XCTestCase {
    let home = Util.home

    func testRootsAndSystemLocationsAreProtected() {
        for p in ["/", "/System", "/System/Library/CoreServices", "/usr", "/usr/local/bin", "/bin", "/sbin",
                  "/Library", "/Library/Preferences/x.plist", "/private/etc/hosts", "/private/var/db"] {
            XCTAssertTrue(Shredder.isProtected(p), p)
        }
    }

    func testSymlinkedSystemPathsResolve() {
        // /etc, /tmp and /var are links into /private on macOS.
        XCTAssertTrue(Shredder.isProtected("/etc"))
        XCTAssertTrue(Shredder.isProtected("/etc/hosts"))
        XCTAssertTrue(Shredder.isProtected("/tmp"))
        XCTAssertTrue(Shredder.isProtected("/var"))
    }

    func testTopLevelFoldersAreProtected() {
        for p in ["/Applications", "/Users", "/Volumes", "/private", "/private/tmp", "/opt"] {
            XCTAssertTrue(Shredder.isProtected(p), p)
        }
    }

    func testHomeStandardFoldersAndTheirParentsAreProtected() {
        XCTAssertTrue(Shredder.isProtected(home))
        XCTAssertTrue(Shredder.isProtected(home + "/"))
        XCTAssertTrue(Shredder.isProtected((home as NSString).deletingLastPathComponent))   // contains home
        for f in ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public", "Applications"] {
            XCTAssertTrue(Shredder.isProtected(home + "/" + f), f)
        }
        XCTAssertTrue(Shredder.isProtected(home + "/Documents/../Documents"))
        XCTAssertTrue(Shredder.isProtected(home + "/Documents/./"))
    }

    func testOrdinaryFilesAndFoldersAreAllowed() throws {
        XCTAssertFalse(Shredder.isProtected(home + "/Documents/secret.txt"))
        XCTAssertFalse(Shredder.isProtected(home + "/Documents/Old projects"))
        XCTAssertFalse(Shredder.isProtected(home + "/Library/Caches/com.example.app"))
        XCTAssertFalse(Shredder.isProtected("/Applications/Example.app"))

        let t = try TestFolder()
        let f = try t.file("a/b.txt")
        XCTAssertFalse(Shredder.isProtected(f.path))
        XCTAssertFalse(Shredder.isProtected(t.path))
    }

    func testLinkToAProtectedFolderIsProtected() throws {
        let t = try TestFolder()
        let link = t.sub("home-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: home))
        XCTAssertTrue(Shredder.isProtected(link.path))
    }
}
