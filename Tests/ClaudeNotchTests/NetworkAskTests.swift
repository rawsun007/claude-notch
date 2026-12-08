import XCTest
@testable import ClaudeNotch

final class NetworkAskTests: XCTestCase {
    func testNetworkToolsGetPlainTitle() {
        XCTAssertEqual(humanTitle(for: "SandboxNetworkAccess"), "Allow network access")
        XCTAssertEqual(humanTitle(for: "Bash"), "Run shell command")
        XCTAssertEqual(humanTitle(for: "Frobnicate"), "Run Frobnicate")
    }

    func testAnMCPToolThatMentionsNetworkIsStillATool() {
        XCTAssertEqual(humanTitle(for: "mcp__netbox__network_list"), "Run mcp__netbox__network_list")
    }

    func testHostShowsOnTheCard() {
        XCTAssertEqual(humanDetail(for: "SandboxNetworkAccess", input: ["host": "registry.npmjs.org"]), "registry.npmjs.org")
        XCTAssertEqual(NetworkAsk.host(in: ["hostname": " example.com "]), "example.com")
    }

    func testNoHostMeansNoGuess() {
        XCTAssertNil(NetworkAsk.host(in: [:]))
        XCTAssertNil(NetworkAsk.host(in: ["host": "https://a.com/x"]))
        XCTAssertNil(NetworkAsk.host(in: ["host": "two words"]))
    }
}
