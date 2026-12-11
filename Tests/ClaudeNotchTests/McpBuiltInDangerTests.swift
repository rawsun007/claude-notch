import XCTest
@testable import ClaudeNotch

/// Built-in MCP tools that run commands or destroy data are dangerous cards.
/// Clicks, keystrokes and reads are not: a danger flag overrides Always-allow
/// rules, so flagging them would make computer use unusable.
final class McpBuiltInDangerTests: XCTestCase {
    private let builtIn = McpServerInfo(name: "desktop", source: "sdk", builtIn: true)
    private let user = McpServerInfo(name: "desktop", source: "user", builtIn: false)

    func testRunningOrDestroyingIsDangerous() {
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__desktop__run_command"))
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__shell__execute"))
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__files__deleteFile"))
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__files__write-file"))
    }

    func testAnyWordCountsNotJustTheFirst() {
        XCTAssertNotNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__files__list_and_delete"))
    }

    func testClicksKeysAndReadsAreNot() {
        for tool in ["mcp__computer__click", "mcp__computer__type_text", "mcp__computer__key",
                     "mcp__computer__scroll", "mcp__computer__screenshot", "mcp__files__list_directory",
                     "mcp__files__getFile"] {
            XCTAssertNil(McpBuiltInDanger.reason(server: builtIn, toolName: tool), tool)
        }
    }

    func testAWordInsideAnotherIsNotAMatch() {
        // "rm" inside "format", "run" inside "truncate": whole words only.
        XCTAssertNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__x__format_text"))
        XCTAssertNil(McpBuiltInDanger.reason(server: builtIn, toolName: "mcp__x__truncate"))
    }

    func testAServerThatIsNotBuiltInIsLeftAlone() {
        XCTAssertNil(McpBuiltInDanger.reason(server: user, toolName: "mcp__desktop__run_command"))
        XCTAssertNil(McpBuiltInDanger.reason(server: nil, toolName: "mcp__desktop__run_command"))
    }

    func testNameParsing() {
        XCTAssertEqual(McpBuiltInDanger.baseName("mcp__computer__click"), "click")
        XCTAssertEqual(McpBuiltInDanger.baseName("Bash"), "Bash")
        XCTAssertEqual(McpBuiltInDanger.words("runCommand"), ["run", "command"])
        XCTAssertEqual(McpBuiltInDanger.words("run_SQL"), ["run", "sql"])
        XCTAssertEqual(McpBuiltInDanger.words("_click"), ["click"])
        XCTAssertEqual(McpBuiltInDanger.words("ListFiles"), ["list", "files"])
    }
}
