import XCTest
@testable import ClaudeNotch

final class InFlightGateTests: XCTestCase {
    func testTheGateFoldsRequestsIntoOneMoreRun() {
        var gate = InFlightGate()
        XCTAssertTrue(gate.begin("a"))
        XCTAssertFalse(gate.begin("a")); XCTAssertFalse(gate.begin("a"))
        XCTAssertTrue(gate.begin("b"), "another transcript is not held up")
        XCTAssertTrue(gate.finish("a"), "asked again while running: once more")
        XCTAssertFalse(gate.finish("a"))
        XCTAssertTrue(gate.begin("a"), "free again")
    }
}
