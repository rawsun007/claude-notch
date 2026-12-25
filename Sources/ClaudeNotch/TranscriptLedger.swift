import Foundation

/// What one transcript has told us so far, and how far into it we have read.
///
/// A transcript only ever grows at the end, but the notch used to read it whole
/// each time: once for the session meter on nearly every tool call, and again
/// for today's cost. In a long session that is hundreds of megabytes per read,
/// several reads at once, and gigabytes of memory. A ledger keeps the totals
/// and its place in the file, so a refresh reads only the lines added since.
///
/// It starts over when the file is not the one it was reading: replaced by
/// another (inode), cut shorter, or rewritten in place (the bytes just before
/// our position changed). One lock per transcript, so the same file is never
/// read twice at the same time.
final class TranscriptLedger: @unchecked Sendable {
    private static let chunkBytes = 1 << 20
    /// A single line longer than this is skipped rather than held in memory.
    private static let maxLineBytes = 64 << 20
    /// Wide enough to hold a whole turn, ids included: turns often end alike.
    private static let anchorBytes: UInt64 = 1024

    private let path: String
    private let maxBytes: UInt64
    private let lock = NSLock()

    // Where we are.
    private var offset: UInt64 = 0
    private var inode: UInt64 = 0
    private var size: UInt64 = 0
    private var modified = timespec()
    private var anchor = Data()
    private var skippingLongLine = false

    // What we know.
    private var billed = Set<String>()   // message.id, see `isFirstLine(of:seen:)`
    private var records: [ClaudeUsageReader.UsageRecord] = []
    private var meter = ClaudeUsageReader.SessionMeter()
    private var sawUsage = false

    /// Bytes read from disk so far. Only the tests look at it: it is how they
    /// prove a refresh does not go back to the start.
    private var bytesReadTotal: UInt64 = 0
    var bytesRead: UInt64 { lock.withLock { bytesReadTotal } }

    init(path: String, maxBytes: Int = ClaudeUsageReader.maxTranscriptBytes) {
        self.path = path
        self.maxBytes = UInt64(max(maxBytes, 0))
    }

    /// Nil when the file can't be read or has no assistant usage yet.
    func currentMeter() -> ClaudeUsageReader.SessionMeter? {
        lock.withLock {
            guard refresh(), sawUsage else { return nil }
            var now = meter
            // Self-consistent default; callers with the user's ContextWindowMode
            // recompute via `contextPercent(tokens:model:mode:)`.
            now.contextPercent = ClaudeUsageReader.contextPercent(tokens: now.contextTokens, model: now.model, mode: .auto)
            return now
        }
    }

    func currentRecords() -> [ClaudeUsageReader.UsageRecord] {
        lock.withLock { refresh() ? records : [] }
    }

    // MARK: - Reading (call with the lock held)

    private func refresh() -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else {
            startOver()
            return false
        }
        defer { try? handle.close() }
        var info = stat()
        guard fstat(handle.fileDescriptor, &info) == 0 else { return false }
        let newSize = UInt64(max(info.st_size, 0)), newInode = UInt64(info.st_ino)
        if newInode == inode, newSize == size,
           info.st_mtimespec.tv_sec == modified.tv_sec,
           info.st_mtimespec.tv_nsec == modified.tv_nsec { return true }

        if newInode != inode || newSize < offset || !anchorStillMatches(handle) { startOver() }
        // Past the ceiling, keep the totals we have: a session's cost must not
        // drop to nothing because its transcript grew by one more line.
        guard newSize <= maxBytes else { return offset > 0 }
        readNewLines(handle)
        inode = newInode
        size = newSize
        modified = info.st_mtimespec
        rememberAnchor(handle)
        return true
    }

    private func startOver() {
        offset = 0; inode = 0; size = 0; modified = timespec()
        anchor = Data(); skippingLongLine = false
        billed = []; records = []
        meter = ClaudeUsageReader.SessionMeter(); sawUsage = false
    }

    private func read(_ handle: FileHandle, _ count: Int) -> Data {
        let data = (try? handle.read(upToCount: count)) ?? Data()
        bytesReadTotal += UInt64(data.count)
        return data
    }

    private func anchorStillMatches(_ handle: FileHandle) -> Bool {
        guard !anchor.isEmpty else { return offset == 0 }
        guard (try? handle.seek(toOffset: offset - UInt64(anchor.count))) != nil else { return false }
        return read(handle, anchor.count) == anchor
    }

    private func rememberAnchor(_ handle: FileHandle) {
        let count = min(offset, Self.anchorBytes)
        guard count > 0, (try? handle.seek(toOffset: offset - count)) != nil else { anchor = Data(); return }
        anchor = read(handle, Int(count))
    }

    private static func newline(in data: Data, from start: Data.Index) -> Data.Index? {
        let from = start - data.startIndex
        return data.withUnsafeBytes { raw -> Data.Index? in
            guard from < raw.count, let base = raw.baseAddress,
                  let hit = memchr(base + from, 0x0A, raw.count - from) else { return nil }
            return data.startIndex + (UnsafeRawPointer(hit) - base)
        }
    }

    /// Consume every complete line from `offset` to the end of the file.
    private func readNewLines(_ handle: FileHandle) {
        guard (try? handle.seek(toOffset: offset)) != nil else { return }
        var partial = Data()
        while true {
            // JSONSerialization hands back autoreleased objects, and a worker
            // thread may not drain them until it goes idle.
            let more = autoreleasepool { () -> Bool in
                let chunk = read(handle, Self.chunkBytes)
                guard !chunk.isEmpty else { return false }
                var start = chunk.startIndex
                while let newline = Self.newline(in: chunk, from: start) {
                    if skippingLongLine {
                        skippingLongLine = false
                    } else if partial.isEmpty {
                        _ = consume(chunk[start..<newline])
                    } else {
                        partial.append(chunk[start..<newline])
                        _ = consume(partial)
                    }
                    offset += UInt64(partial.isEmpty ? newline - start + 1 : partial.count + 1)
                    partial = Data()
                    start = chunk.index(after: newline)
                }
                let rest = chunk[start...]
                if skippingLongLine {
                    offset += UInt64(rest.count)
                } else {
                    partial.append(rest)
                    if partial.count > Self.maxLineBytes {
                        offset += UInt64(partial.count)
                        partial = Data()
                        skippingLongLine = true
                    }
                }
                return true
            }
            if !more { break }
        }
        // The last line may be complete without its newline yet. A cut-off line
        // never parses, so it stays unread until the rest of it arrives.
        if !partial.isEmpty, autoreleasepool(invoking: { consume(partial) }) {
            offset += UInt64(partial.count)
        }
    }

    // MARK: - One line

    private static let usageKey = Data(#""usage""#.utf8)
    private static let compactKey = Data(#""isCompactSummary""#.utf8)

    /// Most lines, and nearly all the large ones, are tool output and prompts
    /// that say nothing about usage. Looking for the key first saves parsing
    /// them. Inside a JSON string the quotes are escaped, so text that merely
    /// mentions "usage" does not match.
    static func mayMatter(_ line: Data) -> Bool {
        line.withUnsafeBytes { hay -> Bool in
            guard let base = hay.baseAddress else { return false }
            return [usageKey, compactKey].contains { key in
                key.withUnsafeBytes { memmem(base, hay.count, $0.baseAddress!, $0.count) != nil }
            }
        }
    }

    /// True when the line was a whole JSON object that was taken into account.
    private func consume(_ line: Data) -> Bool {
        guard Self.mayMatter(line),
              let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
        else { return false }

        // The compaction boundary. Everything above it is no longer in the
        // window: the session now holds a summary of it. The occupancy of
        // the last turn before a compaction is the single most misleading
        // number the meter can show: it is the reading that made the bar
        // sit in the red immediately after the compaction that emptied it.
        //
        // How full the window is now cannot be known until the next turn
        // reports its own usage, and 0 is the honest stand-in: it is what
        // the session is closest to, and the next turn corrects it.
        if (obj["isCompactSummary"] as? Bool) == true {
            meter.contextTokens = 0
            return true
        }

        guard let msg = obj["message"] as? [String: Any],
              (msg["role"] as? String) == "assistant",
              let u = msg["usage"] as? [String: Any]
        else { return true }

        let input = (u["input_tokens"] as? Int) ?? 0
        let output = (u["output_tokens"] as? Int) ?? 0
        let cacheRead = (u["cache_read_input_tokens"] as? Int) ?? 0
        let cacheCreation = (u["cache_creation_input_tokens"] as? Int) ?? 0
        let named = msg["model"] as? String
        let model = named ?? meter.model
        sawUsage = true

        // Subagent (Task) turns are real spend, so their cost counts: the
        // 7-day project/usage totals include them, and the session meter has
        // to agree or the notch's per-session cost never sums to the project
        // figure.
        //
        // Charged once per message, not once per line: one API response is
        // written out as several lines that all repeat the same usage.
        if ClaudeUsageReader.isFirstLine(of: msg, seen: &billed) {
            func price(_ model: String) -> Double {
                ClaudeUsageReader.cost(usage: u, input: input, output: output, cacheRead: cacheRead, model: model)
            }
            meter.costUSD += price(model)
            if let ts = ClaudeUsageReader.timestamp(obj["timestamp"]) {
                let model = named ?? "unknown"
                records.append(ClaudeUsageReader.UsageRecord(
                    ts: ts,
                    model: model,
                    tokens: ClaudeUsageReader.Tokens(input: input, output: output, cacheRead: cacheRead,
                                                     cacheCreation: cacheCreation, costUSD: price(model)),
                    sessionId: obj["sessionId"] as? String,
                    cwd: (obj["cwd"] as? String) ?? ""))
            }
        }

        // But subagents run in their own small, fresh context (shared in the
        // transcript as `isSidechain: true`), so the live context/model
        // readings must come only from the MAIN thread's latest turn:
        // treating a subagent turn as "latest" would crater the occupancy.
        if (obj["isSidechain"] as? Bool) == true { return true }
        meter.model = model
        meter.contextTokens = input + cacheRead + cacheCreation
        return true
    }
}

/// The ledgers in use, one per transcript path.
enum TranscriptLedgers {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var open: [String: (ledger: TranscriptLedger, used: Date)] = [:]

    static func ledger(for path: String, now: Date = Date()) -> TranscriptLedger {
        lock.withLock {
            let ledger = open[path]?.ledger ?? TranscriptLedger(path: path)
            open[path] = (ledger, now)
            return ledger
        }
    }

    /// Let go of transcripts that aged out of the usage window or were deleted.
    /// One the session meter is still reading stays, wherever it lives.
    static func retire(keeping paths: Set<String>, idleFor idle: TimeInterval = 3600, now: Date = Date()) {
        lock.withLock {
            open = open.filter { paths.contains($0.key) || now.timeIntervalSince($0.value.used) < idle }
        }
    }

    static var count: Int { lock.withLock { open.count } }
}
