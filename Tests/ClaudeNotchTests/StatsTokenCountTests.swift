import XCTest
@testable import ClaudeNotch

/// Claude Code before 2.1.354 counted a response once per transcript line, so
/// the lifetime tokens in its stats file came out two to three times too high.
final class StatsTokenCountTests: XCTestCase {
    private func stats(_ version: String) throws -> ClaudeStatsCache.Stats {
        try XCTUnwrap(ClaudeStatsCache.parse(Data("""
        {"version":5,\(version)"totalSessions":2,"totalMessages":24,
         "modelUsage":{"claude-opus-5":{"inputTokens":1500000,"outputTokens":0}}}
        """.utf8)))
    }

    func testVersionSixCountsEachResponseOnce() throws {
        let s = try stats(#""dailyModelTokensVersion":6,"#)
        XCTAssertTrue(s.countsEachResponseOnce)
        XCTAssertEqual(SettingsView.lifetimeTokens(s), "1.5m")
        XCTAssertNil(SettingsView.tokenCountNote(s))
    }

    func testLaterVersionsAreTrusted() throws {
        XCTAssertTrue(try stats(#""dailyModelTokensVersion":7,"#).countsEachResponseOnce)
    }

    func testOlderOrUnmarkedFilesAreACeiling() throws {
        for v in [#""dailyModelTokensVersion":5,"#, ""] {
            let s = try stats(v)
            XCTAssertFalse(s.countsEachResponseOnce)
            XCTAssertTrue(SettingsView.lifetimeTokens(s).contains("1.5m"))
            XCTAssertNotEqual(SettingsView.lifetimeTokens(s), "1.5m")
            XCTAssertTrue(try XCTUnwrap(SettingsView.tokenCountNote(s)).contains("/usage"))
        }
    }

    func testNothingToSayWithoutTokens() throws {
        let s = try XCTUnwrap(ClaudeStatsCache.parse(Data(#"{"totalSessions":1}"#.utf8)))
        XCTAssertNil(SettingsView.tokenCountNote(s))
        XCTAssertEqual(SettingsView.lifetimeTokens(s), "0")
    }

    func testOnlyTheTokensAreInDoubt() throws {
        let s = try stats(#""dailyModelTokensVersion":5,"#)
        XCTAssertEqual(s.totalSessions, 2)
        XCTAssertEqual(s.totalMessages, 24)
    }
}
