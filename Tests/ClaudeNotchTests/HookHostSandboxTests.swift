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
