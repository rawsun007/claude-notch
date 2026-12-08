import XCTest
@testable import ClaudeNotch

final class TurnReplyTests: XCTestCase {
    private func lines(_ s: [String]) -> [Substring] { s.map { Substring($0) } }

    private let prompt1 = #"{"type":"user","message":{"role":"user","content":"first"}}"#
    private let reply1 = #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"first answer"}]}}"#
    private let prompt2 = #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"second"}]}}"#
    private let toolUse = #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"t","name":"Bash","input":{}}]}}"#
    private let toolResult = #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"ok"}]}}"#
    private let reply2 = #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"second answer"}]}}"#

    func testTheTurnsOwnReplyIsFound() {
        XCTAssertEqual(TurnReply.lastText(inLines: lines([prompt1, reply1, prompt2, toolUse, toolResult, reply2])),
                       "second answer")
    }

    func testATurnWithNoTextDoesNotBorrowThePreviousReply() {
        XCTAssertNil(TurnReply.lastText(inLines: lines([prompt1, reply1, prompt2, toolUse])))
        XCTAssertNil(TurnReply.lastText(inLines: lines([prompt1, reply1, prompt2])))
    }

    func testAToolResultIsMidTurnNotATurnStart() {
        XCTAssertEqual(TurnReply.lastText(inLines: lines([prompt1, reply1, toolUse, toolResult])), "first answer")
    }

    func testASystemInjectedUserLineDoesNotStartATurn() {
        let meta = #"{"type":"user","isMeta":true,"message":{"role":"user","content":"<reminder>"}}"#
        XCTAssertEqual(TurnReply.lastText(inLines: lines([prompt1, reply1, meta])), "first answer")
    }

    func testPlainStringContentAndGarbageLines() {
        let plain = #"{"role":"assistant","content":"plain reply"}"#
        XCTAssertEqual(TurnReply.lastText(inLines: lines([prompt1, "not json", plain])), "plain reply")
        XCTAssertNil(TurnReply.lastText(inLines: []))
    }

    func testAnInterruptedTurnKeepsItsPartialReply() {
        let stop = #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#
        XCTAssertEqual(TurnReply.lastText(inLines: lines([prompt1, reply1, prompt2, reply2, stop])), "second answer")
    }
}
