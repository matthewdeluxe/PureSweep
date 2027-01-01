import Foundation
import XCTest
@testable import PureSweep

/// Parsing only: nothing here runs launchctl or changes a login item.
final class LoginItemsParsingTests: XCTestCase {
    func testParseOverridesCurrentFormat() {
        let out = "disabled services = {\n\t\"com.example.agent\" => disabled\n\t\"com.example.other\" => enabled\n\t\"com.apple.ftpd\" => disabled\n}\n\n"
        XCTAssertEqual(LoginItem.parseOverrides(out),
                       ["com.example.agent": true, "com.example.other": false, "com.apple.ftpd": true])
    }

    func testParseOverridesOlderFormat() {
        let m = LoginItem.parseOverrides("disabled services = {\n\t\"a.b\" => true\n\t\"c.d\" => false\n}\n")
        XCTAssertEqual(m, ["a.b": true, "c.d": false])
    }

    func testParseOverridesIgnoresNoise() {
        XCTAssertEqual(LoginItem.parseOverrides(""), [:])
        XCTAssertEqual(LoginItem.parseOverrides("Could not find domain for gui/0\n"), [:])
        XCTAssertEqual(LoginItem.parseOverrides("\"x\" => disabled => extra\n"), [:])
    }

    func testMakeUsesProgramArgumentsAndAppName() {
        let d: [String: Any] = ["Label": "com.example.helper",
                                "ProgramArguments": ["/Applications/Example.app/Contents/MacOS/Helper", "--flag"],
                                "RunAtLoad": true]
        let item = LoginItem.make(plist: d, path: "/x.plist", scope: .user, overrides: [:])
        XCTAssertEqual(item?.label, "com.example.helper")
        XCTAssertEqual(item?.name, "Example")
        XCTAssertEqual(item?.program, "/Applications/Example.app/Contents/MacOS/Helper")
        XCTAssertEqual(item?.plistPath, "/x.plist")
        XCTAssertEqual(item?.runsAtLoad, true)
        XCTAssertEqual(item?.isEnabled, true)
    }

    func testProgramWinsOverProgramArguments() {
        let d: [String: Any] = ["Label": "l", "Program": "/usr/local/bin/tool", "ProgramArguments": ["/other"]]
        let item = LoginItem.make(plist: d, path: "", scope: .agents, overrides: [:])
        XCTAssertEqual(item?.program, "/usr/local/bin/tool")
        XCTAssertEqual(item?.name, "l")             // not inside an app: falls back to the label
        XCTAssertEqual(item?.runsAtLoad, false)
    }

    func testDisabledKeyAndOverrides() {
        let off: [String: Any] = ["Label": "a", "Program": "/bin/a", "Disabled": true]
        XCTAssertEqual(LoginItem.make(plist: off, path: "", scope: .user, overrides: [:])?.isEnabled, false)
        // launchctl's override database wins over the plist, both ways.
        XCTAssertEqual(LoginItem.make(plist: off, path: "", scope: .user, overrides: ["a": false])?.isEnabled, true)
        let on: [String: Any] = ["Label": "a", "Program": "/bin/a"]
        XCTAssertEqual(LoginItem.make(plist: on, path: "", scope: .user, overrides: ["a": true])?.isEnabled, false)
        XCTAssertEqual(LoginItem.make(plist: on, path: "", scope: .user, overrides: ["other": true])?.isEnabled, true)
    }

    func testMissingLabelIsSkipped() {
        XCTAssertNil(LoginItem.make(plist: ["Program": "/bin/a"], path: "", scope: .user, overrides: [:]))
        XCTAssertNil(LoginItem.make(plist: ["Label": ""], path: "", scope: .user, overrides: [:]))
        XCTAssertNil(LoginItem.make(plist: ["Label": 5], path: "", scope: .user, overrides: [:]))
    }

    func testDisplayName() {
        XCTAssertEqual(LoginItem.displayName(label: "l", program: "/Applications/Foo.app/Contents/Library/LoginItems/H.app/Contents/MacOS/H"), "H")
        XCTAssertEqual(LoginItem.displayName(label: "l", program: "/Library/Application Support/X/agent"), "l")
        XCTAssertEqual(LoginItem.displayName(label: "l", program: ""), "l")
        XCTAssertEqual(LoginItem.displayName(label: "l", program: "relative/Thing.app/x"), "l")
    }

    func testDaemonsNeedAdmin() {
        let d: [String: Any] = ["Label": "a", "Program": "/bin/a"]
        XCTAssertEqual(LoginItem.make(plist: d, path: "", scope: .daemons, overrides: [:])?.needsAdmin, true)
        XCTAssertEqual(LoginItem.make(plist: d, path: "", scope: .user, overrides: [:])?.needsAdmin, false)
    }
}
