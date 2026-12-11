import XCTest
@testable import ClaudeNotch

/// The model and context window that tool, permission and Stop hooks carry
/// from Claude Code 2.1.345.
final class HookSessionFactsTests: XCTestCase {
    func testReadsModelAndWindow() {
        let f = HookSessionFacts.parse(["model": "claude-opus-4-7",
                                        "context_window": ["context_window_size": 1_000_000]])
        XCTAssertEqual(f.model, "claude-opus-4-7")
        XCTAssertEqual(f.contextWindow, 1_000_000)
    }

    func testAnOlderPayloadHasNeither() {
        XCTAssertTrue(HookSessionFacts.parse(["tool_name": "Bash"]).isEmpty)
    }

    func testAWindowOutsideARealRangeIsDropped() {
        XCTAssertNil(HookSessionFacts.parse(["context_window": ["context_window_size": 0]]).contextWindow)
        XCTAssertNil(HookSessionFacts.parse(["context_window": ["context_window_size": -5]]).contextWindow)
        XCTAssertNil(HookSessionFacts.parse(["context_window": ["context_window_size": 99_000_000_000]]).contextWindow)
        XCTAssertNil(HookSessionFacts.parse(["context_window": ["context_window_size": "200000"]]).contextWindow)
        XCTAssertNil(HookSessionFacts.parse(["context_window": 200_000]).contextWindow)
    }

    func testAModelIsCleanedAndCapped() {
        let f = HookSessionFacts.parse(["model": " claude\u{0007}-x " + String(repeating: "y", count: 500)])
        XCTAssertEqual(f.model?.count, HookSessionFacts.maxModelLength)
        XCTAssertFalse(f.model?.contains("\u{0007}") ?? true)
        XCTAssertNil(HookSessionFacts.parse(["model": "   "]).model)
    }
}
