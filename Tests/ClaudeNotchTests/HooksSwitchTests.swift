import XCTest
@testable import ClaudeNotch

/// `disableAllHooks` silences every card, so the app has to notice it.
final class HooksSwitchTests: XCTestCase {
    private let on = Data(#"{"disableAllHooks":true}"#.utf8)
    private let off = Data(#"{"disableAllHooks":false}"#.utf8)

    func testOnlyARealTrueCounts() {
        XCTAssertTrue(HooksSwitch.isOff(in: on))
        for s in [#"{"disableAllHooks":false}"#, #"{"disableAllHooks":"true"}"#, "{}", "nope", "[]"] {
            XCTAssertFalse(HooksSwitch.isOff(in: Data(s.utf8)), s)
        }
        XCTAssertFalse(HooksSwitch.isOff(in: nil))
    }

    func testTheOrganizationIsNamedFirst() {
        XCTAssertEqual(HooksSwitch.source(user: on, managed: on), .organization)
        XCTAssertEqual(HooksSwitch.source(user: on, managed: nil), .user)
        XCTAssertEqual(HooksSwitch.source(user: on, managed: off), .user)
        XCTAssertNil(HooksSwitch.source(user: off, managed: nil))
    }

    func testTurningOnKeepsEveryOtherKey() throws {
        let out = try HooksSwitch.turningOn(in: Data(#"{"disableAllHooks":true,"model":"opus","hooks":{"Stop":[]}}"#.utf8))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: out) as? [String: Any])
        XCTAssertNil(root["disableAllHooks"])
        XCTAssertEqual(root["model"] as? String, "opus")
        XCTAssertNotNil(root["hooks"])
    }

    func testABrokenFileIsLeftAlone() throws {
        let path = NSTemporaryDirectory() + "hooks-switch-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try Data("{ not json".utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertThrowsError(try HooksSwitch.turnOn(path: path))
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "{ not json")
        XCTAssertNoThrow(try HooksSwitch.turnOn(path: path + ".missing"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: path + ".missing"))
    }

    func testTheFixIsSeenByTheDetector() throws {
        let path = NSTemporaryDirectory() + "hooks-switch-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try on.write(to: URL(fileURLWithPath: path))
        XCTAssertEqual(HooksSwitch.current(userPath: path, managedPath: path + ".none"), .user)
        try HooksSwitch.turnOn(path: path)
        XCTAssertNil(HooksSwitch.current(userPath: path, managedPath: path + ".none"))
    }

    func testHealthSaysSoEvenAfterARecentHook() {
        let now = Date()
        let s = HookHealth.state(serverHealthy: true, installed: true, switchedOff: .user,
                                 lastHookAt: now.addingTimeInterval(-5), now: now)
        XCTAssertEqual(s, .switchedOff(.user))
        XCTAssertTrue(HookHealth.isProblem(s))
        for source in [HooksSwitch.Source.user, .organization] {
            XCTAssertTrue(HookHealth.summary(.switchedOff(source)).contains("disableAllHooks"))
        }
    }

    func testWorseProblemsComeFirst() {
        XCTAssertEqual(HookHealth.state(serverHealthy: false, installed: true, switchedOff: .user, lastHookAt: nil), .serverDown)
        XCTAssertEqual(HookHealth.state(serverHealthy: true, installed: false, switchedOff: .user, lastHookAt: nil), .notInstalled)
    }
}
