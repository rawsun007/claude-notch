import XCTest
@testable import ClaudeNotch

/// A CLAUDE.md is the only context an agent carries into every task without
/// being asked. The two ways it goes wrong are both quiet: there isn't one, or
/// there is one that stopped being true months ago.
final class ProjectInstructionsTests: XCTestCase {

    private var dir = ""

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cn-proj-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: dir)
        super.tearDown()
    }

    private func write(_ name: String, ageDays: Double = 0) throws {
        let path = (dir as NSString).appendingPathComponent(name)
        try "# instructions".write(toFile: path, atomically: true, encoding: .utf8)
        let when = Date().addingTimeInterval(-ageDays * 24 * 3600)
        try FileManager.default.setAttributes([.modificationDate: when], ofItemAtPath: path)
    }

    func testAProjectWithNoInstructionsIsMissing() {
        XCTAssertEqual(ProjectInstructions.status(cwd: dir), .missing)
    }

    func testARecentFileIsCurrent() throws {
        try write("CLAUDE.md", ageDays: 3)
        guard case .current = ProjectInstructions.status(cwd: dir) else {
            return XCTFail("a file touched three days ago is current")
        }
    }

    func testAnOldFileIsStale() throws {
        try write("CLAUDE.md", ageDays: 90)
        guard case .stale(_, let age) = ProjectInstructions.status(cwd: dir) else {
            return XCTFail("a file untouched for ninety days is stale")
        }
        XCTAssertGreaterThan(age, ProjectInstructions.staleAfter)
    }

    /// Generous on purpose: a stable project can have a correct file nobody has
    /// touched in a month, and nagging about a file that is right is how this
    /// gets switched off.
    func testTheStalenessBarIsGenerous() throws {
        try write("CLAUDE.md", ageDays: 30)
        guard case .current = ProjectInstructions.status(cwd: dir) else {
            return XCTFail("thirty days is not stale")
        }
        XCTAssertGreaterThanOrEqual(ProjectInstructions.staleAfter, 30 * 24 * 3600)
    }

    func testTheOtherNamesCount() throws {
        try write("AGENTS.md", ageDays: 1)
        guard case .current = ProjectInstructions.status(cwd: dir) else {
            return XCTFail("AGENTS.md counts as instructions")
        }
    }

    /// A clock problem is not an ancient file, and treating it as one would be
    /// wrong in the loud direction.
    func testAFutureTimestampIsNotStale() throws {
        try write("CLAUDE.md", ageDays: -5)
        guard case .current = ProjectInstructions.status(cwd: dir) else {
            return XCTFail("a future mtime is not staleness")
        }
    }

    func testANonProjectIsUnknown() {
        XCTAssertEqual(ProjectInstructions.status(cwd: ""), .unknown)
        XCTAssertEqual(ProjectInstructions.status(cwd: "/"), .unknown)
        XCTAssertEqual(ProjectInstructions.status(cwd: "/nonexistent/place"), .unknown)
    }

    // MARK: - Looking up the tree

    private func folder(_ name: String) throws -> String {
        let path = (dir as NSString).appendingPathComponent(name)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    /// Claude Code reads parent folders too, so a session opened in a subfolder
    /// has the project's file whether or not the subfolder has its own.
    func testAParentsFileCoversASubfolder() throws {
        try write("CLAUDE.md", ageDays: 1)
        let deep = try folder("src/components")
        XCTAssertEqual(ProjectInstructions.status(cwd: deep),
                       .current(path: (dir as NSString).appendingPathComponent("CLAUDE.md")))
    }

    func testTheNearestFileWins() throws {
        try write("CLAUDE.md", ageDays: 90)
        let sub = try folder("api")
        try write("api/CLAUDE.md", ageDays: 1)
        guard case .current = ProjectInstructions.status(cwd: sub) else {
            return XCTFail("the subfolder's own file is the one that counts")
        }
    }

    func testTheFileCanLiveInTheDotClaudeFolder() throws {
        _ = try folder(".claude")
        try write(".claude/CLAUDE.md", ageDays: 1)
        guard case .current = ProjectInstructions.status(cwd: dir) else {
            return XCTFail(".claude/CLAUDE.md is a project file too")
        }
    }

    /// A file in the home folder is about the person. It does not mean the
    /// project under it has been described.
    func testTheWalkStopsAtTheHomeFolder() throws {
        try write("CLAUDE.md", ageDays: 1)
        let project = try folder("work/app")
        XCTAssertEqual(ProjectInstructions.status(cwd: project, home: dir), .missing)
        XCTAssertEqual(ProjectInstructions.searchFolders(from: "/Users/me/work/app", home: "/Users/me"),
                       ["/Users/me/work/app", "/Users/me/work"])
    }

    func testTheHomeFolderIsNotAProjectMissingAFile() {
        XCTAssertEqual(ProjectInstructions.status(cwd: dir, home: dir), .unknown)
    }

    // MARK: - Where the session was started

    func testTheTranscriptFolderIsReadFromItsPath() {
        XCTAssertEqual(ProjectInstructions.transcriptFolder(in: "/Users/me/.claude/projects/-Users-me-app/abc.jsonl"),
                       "-Users-me-app")
        XCTAssertNil(ProjectInstructions.transcriptFolder(in: "/Users/me/.codex/sessions/2026/12/27/rollout.jsonl"))
        XCTAssertNil(ProjectInstructions.transcriptFolder(in: ""))
    }

    func testTheStartFolderIsTheParentTheTranscriptIsFiledUnder() {
        XCTAssertEqual(ProjectInstructions.transcriptFolderName(for: "/Users/me/claude mac app/.x"),
                       "-Users-me-claude-mac-app--x")
        XCTAssertEqual(ProjectInstructions.startFolder(cwd: "/Users/me/my app/src/ui", transcriptFolder: "-Users-me-my-app"),
                       "/Users/me/my app")
        XCTAssertNil(ProjectInstructions.startFolder(cwd: "/Users/me/other", transcriptFolder: "-Users-me-my-app"))
    }

    // MARK: - When it is worth saying

    /// Not for a one-line question in a scratch directory.
    func testAQuietSessionIsNotAdvised() {
        XCTAssertFalse(ProjectInstructions.worthAdvising(.missing, toolCalls: 2))
        XCTAssertTrue(ProjectInstructions.worthAdvising(.missing,
                                                        toolCalls: ProjectInstructions.toolCallsBeforeAdvising))
    }

    func testAGoodProjectIsNeverAdvised() {
        XCTAssertFalse(ProjectInstructions.worthAdvising(.current(path: "/x/CLAUDE.md"), toolCalls: 500))
        XCTAssertFalse(ProjectInstructions.worthAdvising(.unknown, toolCalls: 500))
    }

    func testBothProblemsSaySomethingDifferent() {
        let missing = ProjectInstructions.title(.missing)
        let stale = ProjectInstructions.title(.stale(path: "/x/CLAUDE.md", age: 90 * 24 * 3600))
        XCTAssertNotEqual(missing, stale)
        XCTAssertFalse(ProjectInstructions.detail(.missing).isEmpty)
        // The stale one names the file and how old it is, since "it is old" on
        // its own is not actionable.
        let detail = ProjectInstructions.detail(.stale(path: "/x/CLAUDE.md", age: 90 * 24 * 3600))
        XCTAssertTrue(detail.contains("CLAUDE.md"), detail)
        XCTAssertTrue(detail.contains("days"), detail)
        XCTAssertEqual(ProjectInstructions.title(.current(path: "/x")), "")
    }

    // MARK: - On a session

    @MainActor
    private func state(cwd: String, toolCalls: Int) -> AppState {
        let s = AppState()
        s.currentCwd = cwd
        s.upsertSession(id: "s1", cwd: cwd, create: true) { $0.toolCallCount = toolCalls }
        return s
    }

    @MainActor
    func testAProjectIsAdvisedOnceNoMatterHowManySessions() {
        let s = state(cwd: dir, toolCalls: 50)
        s.adviseProjectInstructionsIfNeeded(sessionId: "s1", cwd: dir)
        s.adviseProjectInstructionsIfNeeded(sessionId: "s1", cwd: dir)
        // A second session in the same project must not repeat it.
        s.upsertSession(id: "s2", cwd: dir, create: true) { $0.toolCallCount = 50 }
        s.adviseProjectInstructionsIfNeeded(sessionId: "s2", cwd: dir)

        XCTAssertEqual(s.permissionQueue.filter { $0.toolName == "Instructions" }.count, 1)
    }

    @MainActor
    func testAProjectWithGoodInstructionsHearsNothing() throws {
        try write("CLAUDE.md", ageDays: 1)
        let s = state(cwd: dir, toolCalls: 50)
        s.adviseProjectInstructionsIfNeeded(sessionId: "s1", cwd: dir)
        XCTAssertTrue(s.permissionQueue.isEmpty)
    }

    /// Issue #13: the shell moves, the project does not. A session started in a
    /// project with a CLAUDE.md was told there was none as soon as it worked in
    /// a folder next door.
    @MainActor
    func testVisitingAnotherFolderIsNotAdvised() throws {
        let project = try folder("project")
        try write("project/CLAUDE.md", ageDays: 1)
        let other = try folder("other-repo")

        let s = state(cwd: project, toolCalls: 50)
        s.noteCwdChanged(sessionId: "s1", oldCwd: project, newCwd: other)
        s.noteSession(cwd: other, sessionId: "s1")
        XCTAssertEqual(s.sessions["s1"]?.cwd, other)
        s.adviseProjectInstructionsForLiveSessions()
        XCTAssertTrue(s.permissionQueue.isEmpty)
    }

    /// Moving must not hide the card either: the project it started in is still
    /// the one without a file, and the card names that one.
    @MainActor
    func testTheCardNamesTheFolderTheSessionStartedIn() throws {
        let project = try folder("project")
        let sub = try folder("project/src")
        let s = state(cwd: project, toolCalls: 50)
        s.noteSession(cwd: sub, sessionId: "s1")
        s.adviseProjectInstructionsForLiveSessions()
        s.adviseProjectInstructionsForLiveSessions()
        XCTAssertEqual(s.permissionQueue.map(\.cwd), [project])
    }

    /// The app can open halfway through a session that has already moved. The
    /// transcript is still filed under the folder it started in.
    @MainActor
    func testASessionFirstSeenElsewhereWaitsForItsOwnFolder() throws {
        let project = try folder("project")
        let sub = try folder("project/src")
        let other = try folder("other-repo")
        let transcript = "/Users/me/.claude/projects/"
            + ProjectInstructions.transcriptFolderName(for: project) + "/s1.jsonl"

        let s = state(cwd: other, toolCalls: 50)
        s.noteProjectRoot(sessionId: "s1", cwd: other, transcriptPath: transcript)
        s.adviseProjectInstructionsForLiveSessions()
        XCTAssertTrue(s.permissionQueue.isEmpty, "the other repo is not this session's project")

        s.noteSession(cwd: sub, sessionId: "s1")
        s.noteProjectRoot(sessionId: "s1", cwd: sub, transcriptPath: transcript)
        XCTAssertEqual(s.sessions["s1"]?.projectRoot, project)
        s.adviseProjectInstructionsForLiveSessions()
        XCTAssertEqual(s.permissionQueue.map(\.cwd), [project])
    }

    /// Two sessions in two subfolders are still one project with one old file.
    @MainActor
    func testOneOldFileIsOneCard() throws {
        try write("CLAUDE.md", ageDays: 90)
        let a = try folder("a"), b = try folder("b")
        let s = state(cwd: a, toolCalls: 50)
        s.upsertSession(id: "s2", cwd: b, create: true) { $0.toolCallCount = 50 }
        s.adviseProjectInstructionsForLiveSessions()
        XCTAssertEqual(s.permissionQueue.filter { $0.toolName == "Instructions" }.count, 1)
    }

    /// The same switch that silences the compaction nudge silences this: it is
    /// the same question, "should this app offer advice".
    @MainActor
    func testTheNudgeSettingSilencesIt() {
        let s = state(cwd: dir, toolCalls: 50)
        s.setCompactAdviceEnabled(false)
        s.adviseProjectInstructionsIfNeeded(sessionId: "s1", cwd: dir)
        XCTAssertTrue(s.permissionQueue.isEmpty)
    }
}
