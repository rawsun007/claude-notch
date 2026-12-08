import XCTest
@testable import ClaudeNotch

/// Claude Code 2.1.339: a proxy plus the Bash sandbox sends HTTP hooks through
/// the sandbox's network rules, so the hook's own host must be allowed.
final class HookHostSandboxTests: XCTestCase {

    private func status(enabled: Bool = true, proxy: Bool = true, hosts: Set<String> = []) -> SandboxReader.Status {
        var s = SandboxReader.Status()
        s.enabled = enabled
        s.proxyConfigured = proxy
        s.allowedHosts = hosts
        return s
    }

    func testSandboxPlusProxyWithoutOurHostIsBlocked() {
        XCTAssertTrue(SandboxReader.hookHostBlocked(status(hosts: ["example.com"])))
    }

    func testListedHostIsFine() {
        XCTAssertFalse(SandboxReader.hookHostBlocked(status(hosts: ["127.0.0.1"])))
        XCTAssertFalse(SandboxReader.hookHostBlocked(status(hosts: ["*"])))
    }

    func testNoProxyOrNoSandboxStaysQuiet() {
        XCTAssertFalse(SandboxReader.hookHostBlocked(status(proxy: false)))
        XCTAssertFalse(SandboxReader.hookHostBlocked(status(enabled: false)))
        XCTAssertFalse(SandboxReader.hookHostBlocked(nil))
    }

    func testProxyInSettingsEnvIsSeenInAnyCase() {
        XCTAssertTrue(SandboxReader.envSetsProxy(Data(#"{"env":{"HTTPS_PROXY":"http://p:8080"}}"#.utf8)))
        XCTAssertTrue(SandboxReader.envSetsProxy(Data(#"{"env":{"http_proxy":"http://p:8080"}}"#.utf8)))
        XCTAssertFalse(SandboxReader.envSetsProxy(Data(#"{"env":{"HTTPS_PROXY":""}}"#.utf8)))
        XCTAssertFalse(SandboxReader.envSetsProxy(Data(#"{"env":{"FOO":"bar"}}"#.utf8)))
        XCTAssertFalse(SandboxReader.envSetsProxy(Data("not json".utf8)))
    }

    func testMergeKeepsTheAllowedHosts() throws {
        let layer = try XCTUnwrap(SandboxReader.parseLayer(
            Data(#"{"sandbox":{"enabled":true,"network":{"allowedDomains":["127.0.0.1","a.com"]}}}"#.utf8)))
        let s = SandboxReader.merge([layer])
        XCTAssertEqual(s.allowedHosts, ["127.0.0.1", "a.com"])
    }
}

final class SandboxHookFixTests: XCTestCase {
    private func domains(_ data: Data) throws -> [String] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sb = try XCTUnwrap(root["sandbox"] as? [String: Any])
        let net = try XCTUnwrap(sb["network"] as? [String: Any])
        return try XCTUnwrap(net["allowedDomains"] as? [String])
    }

    func testAddsTheHostAndKeepsEverythingElse() throws {
        let src = Data(#"{"theme":"dark","sandbox":{"enabled":true,"network":{"allowedDomains":["a.com"],"strictAllowlist":true}}}"#.utf8)
        let out = try SandboxHookFix.allowingHook(in: src)
        XCTAssertEqual(try domains(out), ["a.com", "127.0.0.1"])
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: out) as? [String: Any])
        XCTAssertEqual(root["theme"] as? String, "dark")
        let net = ((root["sandbox"] as? [String: Any])?["network"]) as? [String: Any]
        XCTAssertEqual(net?["strictAllowlist"] as? Bool, true)
    }

    func testIsIdempotent() throws {
        let once = try SandboxHookFix.allowingHook(in: Data(#"{}"#.utf8))
        let twice = try SandboxHookFix.allowingHook(in: once)
        XCTAssertEqual(try domains(twice), ["127.0.0.1"])
    }

    func testMissingFileIsCreatedAndBadJSONIsRefused() throws {
        XCTAssertEqual(try domains(SandboxHookFix.allowingHook(in: nil)), ["127.0.0.1"])
        XCTAssertThrowsError(try SandboxHookFix.allowingHook(in: Data("nope".utf8)))
    }
}
