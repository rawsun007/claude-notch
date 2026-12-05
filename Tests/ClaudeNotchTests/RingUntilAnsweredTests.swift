import XCTest
@testable import ClaudeNotch

/// When "Keep ringing until I answer" replays a waiting card's alert.
final class RingUntilAnsweredTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func card(_ age: TimeInterval, expired: Bool = false, id: UUID = UUID()) -> RingUntilAnswered.Waiting {
        .init(id: id, receivedAt: t0.addingTimeInterval(-age), expired: expired)
    }

    func testNothingWaitingNeverRings() {
        XCTAssertNil(RingUntilAnswered.due([], now: t0, lastRing: nil, interval: 5))
    }

    func testAFreshCardWaitsOneInterval() {
        // Its own first chime has just played.
        XCTAssertNil(RingUntilAnswered.due([card(2)], now: t0, lastRing: nil, interval: 5))
        XCTAssertNotNil(RingUntilAnswered.due([card(5)], now: t0, lastRing: nil, interval: 5))
    }

    func testATimerFiringSlightlyEarlyStillRings() {
        XCTAssertNotNil(RingUntilAnswered.due([card(4.7)], now: t0, lastRing: nil, interval: 5))
    }

    func testRingsAtMostOncePerInterval() {
        let c = card(60)
        XCTAssertNil(RingUntilAnswered.due([c], now: t0, lastRing: t0.addingTimeInterval(-2), interval: 5))
        XCTAssertEqual(RingUntilAnswered.due([c], now: t0, lastRing: t0.addingTimeInterval(-5), interval: 5), c)
    }

    func testAStaleCardDoesNotRing() {
        XCTAssertNil(RingUntilAnswered.due([card(300, expired: true)], now: t0, lastRing: nil, interval: 5))
    }

    func testTheOldestLiveCardWins() {
        let old = card(120), newer = card(30), stale = card(400, expired: true)
        XCTAssertEqual(RingUntilAnswered.due([newer, stale, old], now: t0, lastRing: nil, interval: 5), old)
    }

    func testStoredIntervalsAreSnappedToTheOffer() {
        XCTAssertEqual(RingUntilAnswered.clamp(nil), RingUntilAnswered.defaultInterval)
        XCTAssertEqual(RingUntilAnswered.clamp(0.1), 3)
        XCTAssertEqual(RingUntilAnswered.clamp(9), 10)
        XCTAssertEqual(RingUntilAnswered.clamp(10_000), 20)
        XCTAssertEqual(RingUntilAnswered.clamp(.nan), RingUntilAnswered.defaultInterval)
        XCTAssertEqual(RingUntilAnswered.clamp(.infinity), RingUntilAnswered.defaultInterval)
    }
}
