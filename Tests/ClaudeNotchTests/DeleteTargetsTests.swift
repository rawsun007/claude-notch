import XCTest
@testable import ClaudeNotch

/// What a recursive rm would delete, worked out as the shell would. The same
/// table is in linux/tests/test_deletetargets.py.
final class DeleteTargetsTests: XCTestCase {
    private func paths(_ command: String, cwd: String = "/Users/me/app") -> [String] {
        DeleteTargets.paths(in: command, cwd: cwd, home: "/Users/me")
    }

    func testTable() {
        let table: [(String, [String])] = [
            ("rm -rf build", ["~/app/build"]),
            ("rm -r ./build/ ../other", ["~/app/build", "~/other"]),
            ("rm -fR build build", ["~/app/build"]),
            ("rm --recursive --force x", ["~/app/x"]),
            ("rm -rf /tmp/cache", ["/tmp/cache"]),
            ("rm -rf ~", ["~"]),
            ("rm -rf ~/x \"$HOME/y\" ${HOME}", ["~/x", "~/y", "~"]),
            ("rm -rf /", ["/"]),
            ("rm -rf ../..", ["/Users"]),
            ("rm -rf 'my dir' my\\ dir2 \"a b\"", ["~/app/my dir", "~/app/my dir2", "~/app/a b"]),
            ("rm -rf '~/x'", ["~/app/~/x"]),
            ("rm -rf build/*", ["~/app/build/*"]),
            ("rm -rf -- -odd", ["~/app/-odd"]),
            // cd, and what a subshell does to it
            ("cd web && rm -rf dist", ["~/app/web/dist"]),
            ("cd /srv; cd www; rm -rf old", ["/srv/www/old"]),
            ("(cd web && rm -rf a); rm -rf b", ["~/app/web/a", "~/app/b"]),
            ("cd && rm -rf x", ["~/x"]),
            // only the shell knows these
            ("cd \"$DIR\" && rm -rf dist", ["…/dist"]),
            ("cd - && rm -rf dist", ["…/dist"]),
            ("rm -rf \"$DIR\"/*", ["$DIR/*"]),
            ("rm -rf $(cat list) b", ["$(cat list)", "~/app/b"]),
            ("rm -rf `cat list` b", ["`cat list`", "~/app/b"]),
            ("cd \"$(dirname \"$0\")\" && rm -rf build", ["…/build"]),
            // in front of, and around, the command
            ("sudo -u root rm -rf /opt/x", ["/opt/x"]),
            ("FOO=1 rm -rf x", ["~/app/x"]),
            ("/bin/rm -rf x 2>/dev/null >log", ["~/app/x"]),
            ("if true; then rm -rf x; fi", ["~/app/x"]),
            ("bash -c 'cd web && rm -rf dist'", ["~/app/web/dist"]),
            ("rm -rf x # rm -rf y", ["~/app/x"]),
            // not deletes
            ("rm file.txt", []),
            ("git rm -r docs", []),
            ("echo rm -rf x", []),
            ("git commit -m \"drop rm -rf x\"", []),
            ("cat > s.sh <<EOF\nrm -rf x\nEOF", []),
            ("ssh box 'rm -rf x'", []),
            ("", []),
        ]
        for (command, expected) in table {
            XCTAssertEqual(paths(command), expected, command)
        }
    }

    func testAnUnknownFolderIsNeverGuessed() {
        XCTAssertEqual(paths("rm -rf build", cwd: ""), ["…/build"])
    }

    func testLinesAreCappedAndNameTheWorstCases() {
        func lines(_ c: String) -> [String] {
            DeleteTargets.lines(for: "Bash", input: ["command": c], cwd: "/Users/me/app", home: "/Users/me")
        }
        XCTAssertEqual(lines("rm -rf a b c d e").count, DeleteTargets.maxLines + 1)
        XCTAssertTrue(lines("rm -rf a b c d e").last!.contains("2"))
        XCTAssertTrue(lines("rm -rf ~")[0].contains("home"))
        XCTAssertTrue(lines("rm -rf /")[0].contains("disk"))
        XCTAssertEqual(DeleteTargets.lines(for: "Write", input: ["command": "rm -rf x"], cwd: "/"), [])
    }

    @MainActor
    func testTheCardIsTallEnoughForTheLines() {
        func height(_ deletes: [String]) -> CGFloat {
            let r = PermissionRequest(kind: .toolUse, title: "Run", detail: "rm", toolName: "Bash",
                                      source: "Claude Code", cwd: "/tmp", dangerReasons: ["a", "b"], resolver: { _, _ in })
            r.deleteLines = deletes
            return NotchView.size(for: .permission(r)).height
        }
        XCTAssertGreaterThanOrEqual(height(["x", "y"]) - height([]), 28)
    }
}
