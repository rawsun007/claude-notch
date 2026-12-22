import XCTest
@testable import ClaudeNotch

/// Which effort level a new session starts at. The rules are Claude Code's:
/// settings-reference, `effortLevel` and `modelSettings`.
final class EffortSettingsTests: XCTestCase {
    private func level(_ json: String, _ model: String) -> String {
        EffortSettings.level(in: Data(json.utf8), model: model)
    }

    func testEachModelHasItsOwnLevel() {
        let s = #"{"modelSettings":{"claude-opus-5-5":{"effortLevel":"high"},"claude-opus-5-6":{"effortLevel":"low"}}}"#
        XCTAssertEqual(level(s, "claude-opus-5-5"), "High")
        XCTAssertEqual(level(s, "claude-opus-5-6"), "Low")
    }

    func testALevelSavedForTheOldModelDoesNotCarryOver() {
        let s = #"{"effortLevel":"high","modelSettings":{"claude-opus-5-5":{"effortLevel":"xhigh"}}}"#
        XCTAssertEqual(level(s, "claude-opus-5-6"), "Medium")
        XCTAssertEqual(level(s, "claude-sonnet-5-6"), "Medium")
    }

    func testTheTopLevelKeyOnlyCountsForOlderModels() {
        let s = #"{"effortLevel":"high"}"#
        for old in ["claude-opus-5", "claude-sonnet-4-6", "claude-haiku-4-5-20251001"] {
            XCTAssertEqual(level(s, old), "High", old)
        }
        for new in ["claude-opus-5-5", "claude-haiku-5-5", "claude-fable-5-2"] {
            XCTAssertEqual(level(s, new), "Auto", new)
        }
    }

    func testAnAliasIsNotMatchedToAnyVersion() {
        let s = #"{"effortLevel":"high","modelSettings":{"claude-opus-5-5":{"effortLevel":"high"}}}"#
        XCTAssertEqual(level(s, "opus"), "Auto")
        XCTAssertEqual(level(s, ""), "Auto")
    }

    func testDatedTaggedAndProviderIdsAreTheSameModel() {
        for id in ["claude-opus-5-5[1m]", "claude-opus-5-5-20261001", "us.anthropic.claude-opus-5-5-v1:0", "claude-opus-5-5"] {
            XCTAssertEqual(EffortSettings.canonical(id), "claude-opus-5-5", id)
        }
        XCTAssertEqual(EffortSettings.canonical("claude-opus-5-20260901"), "claude-opus-5")
    }

    func testTheEnvironmentVariableWins() {
        let s = #"{"env":{"CLAUDE_CODE_EFFORT_LEVEL":"low"},"modelSettings":{"claude-opus-5-6":{"effortLevel":"high"}}}"#
        XCTAssertEqual(level(s, "claude-opus-5-6"), "Low")
    }

    func testAnEntryWithoutALevelIsNotALevel() {
        XCTAssertEqual(level(#"{"modelSettings":{"claude-fable-5-2":{"autoCompactWindow":"auto"}}}"#, "claude-fable-5-2"), "Auto")
    }

    func testOldThinkingBudgetsStillRead() {
        XCTAssertEqual(level(#"{"thinking":{"budget_tokens":9000}}"#, "claude-sonnet-4-6"), "High")
        XCTAssertEqual(level(#"{"thinking":{"type":"disabled"}}"#, "claude-sonnet-4-6"), "Low")
    }

    func testUnreadableSettingsSayNothing() {
        XCTAssertEqual(level("nope", "claude-opus-5-6"), "Auto")
        XCTAssertEqual(EffortSettings.level(in: nil, model: "claude-opus-5-6"), "Auto")
    }
}
