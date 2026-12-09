import Foundation
import XCTest

/// A throwaway folder under the system temporary folder, removed when the test ends.
/// Every test that writes or deletes files works only inside one of these.
final class TestFolder {
    let url: URL
    var path: String { url.path }

    init() throws {
        // Resolve /var -> /private/var so paths match what the scanner reports.
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        url = base.appendingPathComponent("PureSweepTests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func sub(_ rel: String) -> URL { url.appendingPathComponent(rel) }

    /// Creates a file (and its folders) with `size` bytes, last modified `age` seconds ago.
    @discardableResult
    func file(_ rel: String, size: Int = 1000, age: TimeInterval = 3 * day) throws -> URL {
        let u = sub(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: size).write(to: u)
        try setAge(rel, age)
        return u
    }

    @discardableResult
    func dir(_ rel: String, age: TimeInterval = 3 * day) throws -> URL {
        let u = sub(rel)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        try setAge(rel, age)
        return u
    }

    /// Sets the modification date. Call on folders after filling them, since adding a file updates the folder's date.
    func setAge(_ rel: String, _ age: TimeInterval) throws {
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: sub(rel).path)
    }

    /// Makes every folder in the tree old, deepest first, so only the files' own dates matter.
    func ageAllFolders(_ age: TimeInterval = 3 * day) throws {
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])!
        var dirs: [URL] = [url]
        for case let u as URL in e {
            let v = try u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if v.isDirectory == true && v.isSymbolicLink != true { dirs.append(u) }
        }
        for d in dirs.sorted(by: { $0.path.count > $1.path.count }) {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: d.path)
        }
    }

    func exists(_ rel: String) -> Bool { FileManager.default.fileExists(atPath: sub(rel).path) }
}

let day: TimeInterval = 24 * 3600
/// The cutoff the app uses with "keep recent files" on.
var yesterday: Date { Date().addingTimeInterval(-day) }
