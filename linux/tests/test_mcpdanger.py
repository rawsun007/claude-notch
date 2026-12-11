import unittest

from claudenotch import mcpdanger
from claudenotch.state import PermissionCard
from claudenotch import protocol


class McpDangerTests(unittest.TestCase):
    def test_running_or_destroying_is_dangerous(self):
        for tool in ("mcp__desktop__run_command", "mcp__shell__execute",
                     "mcp__files__deleteFile", "mcp__files__write-file",
                     "mcp__files__list_and_delete"):
            self.assertIsNotNone(mcpdanger.reason(True, tool), tool)

    def test_clicks_keys_and_reads_are_not(self):
        for tool in ("mcp__computer__click", "mcp__computer__type_text", "mcp__computer__key",
                     "mcp__computer__screenshot", "mcp__files__list_directory",
                     "mcp__files__getFile", "mcp__x__format_text", "mcp__x__truncate"):
            self.assertIsNone(mcpdanger.reason(True, tool), tool)

    def test_not_built_in_is_left_alone(self):
        self.assertIsNone(mcpdanger.reason(False, "mcp__desktop__run_command"))

    def test_built_in_is_read_strictly(self):
        self.assertTrue(mcpdanger.is_builtin({"mcp_server": {"name": "d", "built_in": True}}))
        self.assertFalse(mcpdanger.is_builtin({"mcp_server": {"name": "d", "built_in": "true"}}))
        self.assertFalse(mcpdanger.is_builtin({"mcp_server": "d"}))
        self.assertFalse(mcpdanger.is_builtin({}))

    def test_words_match_the_mac(self):
        self.assertEqual(mcpdanger.words("runCommand"), ["run", "command"])
        self.assertEqual(mcpdanger.words("run_SQL"), ["run", "sql"])
        self.assertEqual(mcpdanger.words("ListFiles"), ["list", "files"])
        self.assertEqual(mcpdanger.words("_click"), ["click"])

    def test_the_card_carries_it(self):
        held = PermissionCard("mcp__desktop__run_command", {}, "/p", protocol.PERMISSION, builtin_mcp=True)
        self.assertIn(mcpdanger.REASON, held.dangers)
        plain = PermissionCard("mcp__desktop__run_command", {}, "/p", protocol.PERMISSION)
        self.assertEqual(plain.dangers, [])


if __name__ == "__main__":
    unittest.main()
