import XCTest
@testable import ClaudeNotch

final class IdleNoticeTests: XCTestCase {
    func testIdleWhileAnAgentRunsIsNotWaitingOnYou() {
        XCTAssertTrue(IdleNotice.shouldSuppress(notificationType: "idle_prompt", runningAgents: 1))
    }

    func testIdleWithNothingRunningStillShows() {
        XCTAssertFalse(IdleNotice.shouldSuppress(notificationType: "idle_prompt", runningAgents: 0))
    }

    func testOtherNoticesAreNeverHeldBack() {
        XCTAssertFalse(IdleNotice.shouldSuppress(notificationType: "permission_prompt", runningAgents: 3))
        XCTAssertFalse(IdleNotice.shouldSuppress(notificationType: "agent_needs_input", runningAgents: 3))
        XCTAssertFalse(IdleNotice.shouldSuppress(notificationType: nil, runningAgents: 3))
    }
}
