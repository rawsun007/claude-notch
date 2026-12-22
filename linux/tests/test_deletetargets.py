import unittest

from claudenotch import deletetargets as dt
from claudenotch.state import PermissionCard


def paths(command, cwd="/Users/me/app", home="/Users/me"):
    return dt.paths(command, cwd, home)


class Paths(unittest.TestCase):
    # The same table as Tests/ClaudeNotchTests/DeleteTargetsTests.swift.
    TABLE = [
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
        # cd, and what a subshell does to it
        ("cd web && rm -rf dist", ["~/app/web/dist"]),
        ("cd /srv; cd www; rm -rf old", ["/srv/www/old"]),
        ("(cd web && rm -rf a); rm -rf b", ["~/app/web/a", "~/app/b"]),
        ("cd && rm -rf x", ["~/x"]),
        # only the shell knows these
        ("cd \"$DIR\" && rm -rf dist", ["…/dist"]),
        ("cd - && rm -rf dist", ["…/dist"]),
        ("rm -rf \"$DIR\"/*", ["$DIR/*"]),
        ("rm -rf $(cat list) b", ["$(cat list)", "~/app/b"]),
        ("rm -rf `cat list` b", ["`cat list`", "~/app/b"]),
        ("cd \"$(dirname \"$0\")\" && rm -rf build", ["…/build"]),
        # in front of, and around, the command
        ("sudo -u root rm -rf /opt/x", ["/opt/x"]),
        ("FOO=1 rm -rf x", ["~/app/x"]),
        ("/bin/rm -rf x 2>/dev/null >log", ["~/app/x"]),
        ("if true; then rm -rf x; fi", ["~/app/x"]),
        ("bash -c 'cd web && rm -rf dist'", ["~/app/web/dist"]),
        ("rm -rf x # rm -rf y", ["~/app/x"]),
        # not deletes
        ("rm file.txt", []),
        ("git rm -r docs", []),
        ("echo rm -rf x", []),
        ("git commit -m \"drop rm -rf x\"", []),
        ("cat > s.sh <<EOF\nrm -rf x\nEOF", []),
        ("ssh box 'rm -rf x'", []),
        ("", []),
    ]

    def test_table(self):
        for command, expected in self.TABLE:
            with self.subTest(command=command):
                self.assertEqual(paths(command), expected)

    def test_an_unknown_folder_is_never_guessed(self):
        self.assertEqual(paths("rm -rf build", cwd=""), ["…/build"])

    def test_windows_folders(self):
        home, cwd = r"C:\Users\me", r"C:\Users\me\app"
        self.assertEqual(paths("rm -rf build", cwd, home), ["~/app/build"])
        self.assertEqual(paths("cd ../.. && rm -rf x", cwd, home), ["C:/Users/x"])
        self.assertEqual(paths('rm -rf "D:/data/old"', cwd, home), ["D:/data/old"])


class Lines(unittest.TestCase):
    def test_capped_and_the_worst_cases_are_named(self):
        def lines(c, tool="Bash"):
            return dt.lines(tool, {"command": c}, "/Users/me/app", "/Users/me")
        self.assertEqual(lines("rm -rf a b c d e")[-1], "and 2 more")
        self.assertEqual(len(lines("rm -rf a b c d e")), dt.MAX_LINES + 1)
        self.assertIn("home", lines("rm -rf ~")[0])
        self.assertIn("disk", lines("rm -rf /")[0])
        self.assertEqual(lines("rm -rf x", "Write"), [])

    def test_the_card_carries_them(self):
        card = PermissionCard(tool="Bash", tool_input={"command": "cd web && rm -rf dist"}, cwd="/srv/app",
                              kind="permission", resolve=lambda *a: None)
        self.assertEqual(card.deletes, ["Deletes /srv/app/web/dist"])


if __name__ == "__main__":
    unittest.main()
