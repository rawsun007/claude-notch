import XCTest
@testable import ClaudeNotch

final class McpServerInfoTests: XCTestCase {
    func testReadsNameSourceAndBuiltIn() {
        let info = McpServerInfo.parse(["mcp_server": ["name": "computer", "source": "sdk", "built_in": true]])
        XCTAssertEqual(info, McpServerInfo(name: "computer", source: "sdk", builtIn: true))
    }

    func testBuiltInIsOffUnlessExactlyTrue() {
        XCTAssertFalse(McpServerInfo.parse(["mcp_server": ["name": "a"]])!.builtIn)
        XCTAssertFalse(McpServerInfo.parse(["mcp_server": ["name": "a", "built_in": "true"]])!.builtIn)
        XCTAssertFalse(McpServerInfo.parse(["mcp_server": ["name": "a", "built_in": false]])!.builtIn)
    }

    func testNoServerMeansNil() {
        XCTAssertNil(McpServerInfo.parse([:]))
        XCTAssertNil(McpServerInfo.parse(["mcp_server": "x"]))
        XCTAssertNil(McpServerInfo.parse(["mcp_server": ["source": "user"]]))
        XCTAssertNil(McpServerInfo.parse(["mcp_server": ["name": "  \n"]]))
    }

    func testUntrustedTextIsCappedAndStripped() {
        let long = String(repeating: "a", count: 500)
        let info = McpServerInfo.parse(["mcp_server": ["name": "evil\u{0007}\n" + long]])!
        XCTAssertEqual(info.name.count, McpServerInfo.maxLength)
        XCTAssertFalse(info.name.contains("\n"))
    }
}

final class McpBuiltInBadgeTests: XCTestCase {
    func testOnlyBuiltInServersGetABadge() {
        XCTAssertNotNil(mcpBuiltInBadge(McpServerInfo(name: "computer", source: "sdk", builtIn: true)))
        XCTAssertNil(mcpBuiltInBadge(McpServerInfo(name: "github", source: "user", builtIn: false)))
        XCTAssertNil(mcpBuiltInBadge(nil))
    }

    func testTheTooltipNamesTheServer() {
        XCTAssertTrue(mcpBuiltInBadge(McpServerInfo(name: "computer", source: "sdk", builtIn: true))!.help.contains("computer"))
    }
}
