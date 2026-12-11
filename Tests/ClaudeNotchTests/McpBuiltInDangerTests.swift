import XCTest
@testable import ClaudeNotch

/// Built-in MCP servers that act (click, type, run) are dangerous cards;
/// ones that only look, and servers that are not built in, are not.
final class McpBuiltInDangerTests: XCTestCase {
    private let builtIn = McpServerInfo(name: "computer", source: "sdk", builtIn: true)
    private let user = McpServerInfo(name: "computer", source: "user", builtIn: false)

    func testAnActingToolOnABuiltInServerIsDangerous() {
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__computer__click"))
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__computer__type_text"))
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__shell__runCommand"))
    }

    func testAReadingToolIsNot() {
        XCTAssertNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__computer__screenshot"))
        XCTAssertNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__files__list_directory"))
        XCTAssertNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__files__getFile"))
        XCTAssertNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__x__read-text"))
    }

    func testAServerThatIsNotBuiltInIsLeftAlone() {
        XCTAssertNil(McpBuiltInDanger.reason(server: user, toolName: "mcp__computer__click"))
        XCTAssertNil(McpBuiltInDanger.reason(server: nil, toolName: "mcp__computer__click"))
    }

    func testNameParsing() {
        XCTAssertEqual(McpBuiltInDanger.baseName("mcp__computer__click"), "click")
        XCTAssertEqual(McpBuiltInDanger.baseName("Bash"), "Bash")
        XCTAssertEqual(McpBuiltInDanger.firstWord("listFiles"), "list")
        XCTAssertEqual(McpBuiltInDanger.firstWord("get_page"), "get")
        XCTAssertEqual(McpBuiltInDanger.firstWord("_click"), "click")
    }
}
