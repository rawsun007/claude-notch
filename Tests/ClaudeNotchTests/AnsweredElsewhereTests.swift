import XCTest
@testable import ClaudeNotch

final class AnsweredElsewhereTests: XCTestCase {
    func testKeyOrderDoesNotChangeTheSignature() {
        XCTAssertEqual(AnsweredElsewhere.signature(["command": "ls", "description": "list"]),
                       AnsweredElsewhere.signature(["description": "list", "command": "ls"]))
    }

    func testDifferentArgumentsDoNotMatch() {
        let a = AnsweredElsewhere.signature(["command": "npm test"])
        let b = AnsweredElsewhere.signature(["command": "npm run build"])
        XCTAssertFalse(AnsweredElsewhere.matches(cardTool: "Bash", cardSignature: a, ranTool: "Bash", ranSignature: b))
    }

    func testSameToolAndInputMatches() {
        let s = AnsweredElsewhere.signature(["command": "npm test"])
        XCTAssertTrue(AnsweredElsewhere.matches(cardTool: "Bash", cardSignature: s, ranTool: "Bash", ranSignature: s))
        XCTAssertFalse(AnsweredElsewhere.matches(cardTool: "Bash", cardSignature: s, ranTool: "Edit", ranSignature: s))
    }

    func testUnreadableInputNeverMatches() {
        XCTAssertFalse(AnsweredElsewhere.matches(cardTool: "Bash", cardSignature: nil, ranTool: "Bash", ranSignature: "{}"))
        XCTAssertFalse(AnsweredElsewhere.matches(cardTool: "Bash", cardSignature: "", ranTool: "Bash", ranSignature: ""))
        XCTAssertEqual(AnsweredElsewhere.signature(["d": Date()]), "")
    }
}
