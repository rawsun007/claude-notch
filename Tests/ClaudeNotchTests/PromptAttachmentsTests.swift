import XCTest
@testable import ClaudeNotch

/// `attachments` on UserPromptSubmit, from Claude Code 2.1.348.
@MainActor
final class PromptAttachmentsTests: XCTestCase {
    private func summary(_ items: Any?) -> String {
        PromptAttachments.summary(PromptAttachments.counts(items.map { ["attachments": $0] } ?? [:]))
    }

    func testCountsByKind() {
        let image = ["type": "image", "media_type": "image/png", "file_path": "/secret/shot.png"]
        let doc = ["type": "document"]
        XCTAssertEqual(summary([image]), "1 image")
        XCTAssertEqual(summary([image, image]), "2 images")
        XCTAssertEqual(summary([doc, image, doc]), "1 image, 2 documents")
    }

    func testAnythingElseIsIgnored() {
        XCTAssertEqual(summary(nil), "")
        XCTAssertEqual(summary("image"), "")
        XCTAssertEqual(summary([["type": "video"], "image", 3] as [Any]), "")
    }

    func testTheSessionKeepsThemUntilItsNextPrompt() {
        let s = AppState()
        s.upsertSession(id: "attach-1", cwd: "/tmp/attach", create: true) { _ in }
        s.noteUserPrompt("look", sessionId: "attach-1", attachments: "2 images")
        XCTAssertEqual(s.sessions["attach-1"]?.promptAttachments, "2 images")
        XCTAssertEqual(s.lastUserPrompt, "look · 2 images")
        s.noteUserPrompt("thanks", sessionId: "attach-1")
        XCTAssertEqual(s.sessions["attach-1"]?.promptAttachments, "")
        XCTAssertEqual(s.lastUserPrompt, "thanks")
    }

    func testAPromptThatIsOnlyAnImageStillHasALine() {
        let s = AppState()
        s.noteUserPrompt("", sessionId: "attach-2", attachments: "1 image")
        XCTAssertEqual(s.lastUserPrompt, "1 image")
    }
}
