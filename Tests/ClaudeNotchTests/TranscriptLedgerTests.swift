import XCTest
@testable import ClaudeNotch

/// The notch once read a whole transcript on nearly every tool call. These pin
/// down the replacement: it reads only what was added, and still agrees with a
/// reading from scratch however the file changes underneath it.
final class TranscriptLedgerTests: XCTestCase {
    private var dir: URL!
    private var path: String { dir.appendingPathComponent("session.jsonl").path }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("cn-ledger-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func turn(_ id: String, input: Int = 1000, output: Int = 500) -> String {
        #"{"timestamp":"2026-06-01T10:00:00Z","sessionId":"s","cwd":"/p","message":{"id":"\#(id)","role":"assistant","model":"claude-opus-4-8","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#
    }
    private func write(_ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: path)) }
    private func append(_ text: String) throws {
        let h = try XCTUnwrap(FileHandle(forWritingAtPath: path)); defer { try? h.close() }
        try h.seekToEnd(); try h.write(contentsOf: Data(text.utf8))
    }
    private func assertMatchesFreshRead(_ ledger: TranscriptLedger, line: UInt = #line) {
        let a = ledger.currentMeter(), b = TranscriptLedger(path: path).currentMeter()
        XCTAssertEqual(a?.costUSD ?? -1, b?.costUSD ?? -1, accuracy: 1e-9, line: line)
        XCTAssertEqual(a?.contextTokens, b?.contextTokens, line: line)
        XCTAssertEqual(a?.contextPercent, b?.contextPercent, line: line)
        XCTAssertEqual(a?.model, b?.model, line: line)
        XCTAssertEqual(ledger.currentRecords().count, TranscriptLedger(path: path).currentRecords().count, line: line)
    }

    func testARefreshReadsOnlyWhatWasAdded() throws {
        let filler = #"{"type":"user","message":{"role":"user","content":""# + String(repeating: "x", count: 3_000_000) + "\"}}\n"
        try write(filler + turn("a") + "\n")
        let ledger = TranscriptLedger(path: path)
        XCTAssertNotNil(ledger.currentMeter())
        let first = ledger.bytesRead
        XCTAssertGreaterThan(first, 3_000_000)

        for _ in 0..<50 { _ = ledger.currentMeter() }
        XCTAssertEqual(ledger.bytesRead, first, "an unchanged file must not be read at all")

        let added = turn("b") + "\n"
        try append(added)
        assertMatchesFreshRead(ledger)
        XCTAssertEqual(ledger.currentRecords().count, 2)
        XCTAssertLessThan(ledger.bytesRead - first, UInt64(added.utf8.count + 4096))
    }

    func testTheMeterAndTheDailyTotalsShareOneRead() throws {
        try write(turn("a") + "\n" + turn("b") + "\n")
        let ledger = TranscriptLedger(path: path)
        _ = ledger.currentMeter()
        let after = ledger.bytesRead
        XCTAssertEqual(ledger.currentRecords().count, 2)
        XCTAssertEqual(ledger.bytesRead, after)
    }

    func testAHalfWrittenLineWaitsForTheRest() throws {
        let b = turn("b", input: 7000)
        try write(turn("a") + "\n" + b.prefix(b.count - 40))
        let ledger = TranscriptLedger(path: path)
        XCTAssertEqual(ledger.currentMeter()?.contextTokens, 1000)
        try append(b.suffix(40) + "\n")
        XCTAssertEqual(ledger.currentMeter()?.contextTokens, 7000)
        assertMatchesFreshRead(ledger)
    }

    func testALastLineWithoutItsNewlineCountsOnce() throws {
        try write(#"{"message":{"role":"assistant","model":"claude-opus-4-8","usage":{"input_tokens":10,"output_tokens":5}}}"#)
        let ledger = TranscriptLedger(path: path)
        let cost = try XCTUnwrap(ledger.currentMeter()).costUSD
        try append("\n")
        XCTAssertEqual(try XCTUnwrap(ledger.currentMeter()).costUSD, cost, accuracy: 1e-12)
    }

    func testOneMessageSpreadOverTwoReadsIsChargedOnce() throws {
        try write(turn("a") + "\n")
        let ledger = TranscriptLedger(path: path)
        let cost = try XCTUnwrap(ledger.currentMeter()).costUSD
        try append(turn("a") + "\n")
        XCTAssertEqual(try XCTUnwrap(ledger.currentMeter()).costUSD, cost, accuracy: 1e-12)
    }

    func testCutShortReplacedOrRewrittenStartsOver() throws {
        try write((0..<5).map { turn("m\($0)") }.joined(separator: "\n") + "\n")
        let ledger = TranscriptLedger(path: path)
        XCTAssertEqual(ledger.currentRecords().count, 5)

        try write(turn("m0") + "\n")                                             // shorter
        assertMatchesFreshRead(ledger); XCTAssertEqual(ledger.currentRecords().count, 1)

        let other = (0..<8).map { turn("n\($0)", input: 2000 + $0) }.joined(separator: "\n") + "\n"
        try Data(other.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)     // another file
        assertMatchesFreshRead(ledger); XCTAssertEqual(ledger.currentRecords().count, 8)

        let h = try XCTUnwrap(FileHandle(forWritingAtPath: path))                 // same file, longer, all new
        try h.truncate(atOffset: 0)
        try h.write(contentsOf: Data(((0..<12).map { turn("q\($0)", input: 3000 + $0) }.joined(separator: "\n") + "\n").utf8))
        try h.close()
        assertMatchesFreshRead(ledger); XCTAssertEqual(ledger.currentRecords().count, 12)

        try FileManager.default.removeItem(atPath: path)
        XCTAssertNil(ledger.currentMeter()); XCTAssertTrue(ledger.currentRecords().isEmpty)
    }

    func testCompactionEmptiesTheWindowButKeepsTheCost() throws {
        try write(turn("a", input: 150_000) + "\n")
        let ledger = TranscriptLedger(path: path)
        let before = try XCTUnwrap(ledger.currentMeter())
        XCTAssertGreaterThan(before.contextPercent, 0)
        try append(#"{"isCompactSummary":true,"message":{"role":"user","content":"summary"}}"# + "\n")
        let after = try XCTUnwrap(ledger.currentMeter())
        XCTAssertEqual(after.contextTokens, 0)
        XCTAssertEqual(after.contextPercent, 0)
        XCTAssertEqual(after.costUSD, before.costUSD, accuracy: 1e-12)
    }

    /// A session past the ceiling used to lose its cost altogether.
    func testGrowingPastTheCeilingKeepsTheTotals() throws {
        try write(turn("a") + "\n")
        let ledger = TranscriptLedger(path: path, maxBytes: 400)
        let cost = try XCTUnwrap(ledger.currentMeter()).costUSD
        try append(turn("b") + "\n" + turn("c") + "\n")
        XCTAssertEqual(try XCTUnwrap(ledger.currentMeter()).costUSD, cost, accuracy: 1e-12)
        XCTAssertNil(TranscriptLedger(path: path, maxBytes: 400).currentMeter(), "never opened when too big to begin with")
        XCTAssertGreaterThan(ClaudeUsageReader.maxTranscriptBytes, 1 << 30)
    }

    func testLinesThatCrossAChunkBoundary() throws {
        var lines: [String] = []
        for i in 0..<9 {
            lines.append(#"{"type":"user","text":""# + String(repeating: "é", count: 170_000 + i * 31_337) + "\"}")
            lines.append(turn("m\(i)", input: 100 + i))
        }
        try write(lines.joined(separator: "\n") + "\n")
        let ledger = TranscriptLedger(path: path)
        XCTAssertEqual(ledger.currentRecords().count, 9)
        XCTAssertEqual(ledger.currentMeter()?.contextTokens, 108)
        let whole = ledger.bytesRead
        try append(turn("z", input: 999) + "\n")
        XCTAssertEqual(ledger.currentMeter()?.contextTokens, 999)
        XCTAssertLessThan(ledger.bytesRead - whole, 4096, "the place in the file must be exact")
    }

    func testTextThatMentionsUsageIsNotUsage() {
        XCTAssertFalse(TranscriptLedger.mayMatter(Data(#"{"text":"the \"usage\" key"}"#.utf8)))
        XCTAssertFalse(TranscriptLedger.mayMatter(Data()))
        XCTAssertTrue(TranscriptLedger.mayMatter(Data(turn("a").utf8)))
        XCTAssertTrue(TranscriptLedger.mayMatter(Data(#"{"isCompactSummary":true}"#.utf8)))
    }

    func testManyReadersAtOnceReadTheFileOnce() throws {
        try write((0..<400).map { turn("m\($0)") }.joined(separator: "\n") + "\n")
        let size = UInt64(try Data(contentsOf: URL(fileURLWithPath: path)).count)
        let ledger = TranscriptLedger(path: path)
        DispatchQueue.concurrentPerform(iterations: 32) { _ in _ = ledger.currentMeter(); _ = ledger.currentRecords() }
        XCTAssertEqual(ledger.currentRecords().count, 400)
        XCTAssertLessThan(ledger.bytesRead, size + 2048)
    }

    func testRetireKeepsRecentAndListedPaths() {
        let now = Date(), tag = UUID().uuidString
        let old = TranscriptLedgers.ledger(for: "/t/\(tag)/old", now: now.addingTimeInterval(-7200))
        let listed = TranscriptLedgers.ledger(for: "/t/\(tag)/listed", now: now.addingTimeInterval(-7200))
        let recent = TranscriptLedgers.ledger(for: "/t/\(tag)/recent", now: now.addingTimeInterval(-10))
        TranscriptLedgers.retire(keeping: ["/t/\(tag)/listed"], now: now)
        XCTAssertTrue(TranscriptLedgers.ledger(for: "/t/\(tag)/listed") === listed)
        XCTAssertTrue(TranscriptLedgers.ledger(for: "/t/\(tag)/recent") === recent)
        XCTAssertFalse(TranscriptLedgers.ledger(for: "/t/\(tag)/old") === old)
    }

    func testLastModelComesFromTheLastAssistantTurn() {
        let text = turn("a") + "\n" + #"{"message":{"role":"assistant","model":"claude-haiku-5-5"}}"# + "\n" + #"{"message":{"role":"user"}}"#
        XCTAssertEqual(ClaudeUsageReader.lastModel(in: text), "claude-haiku-5-5")
        XCTAssertNil(ClaudeUsageReader.lastModel(in: "not json"))
    }
}
