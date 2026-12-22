import json
import os
import tempfile
import unittest

from claudenotch import hooksoff as ho


class Source(unittest.TestCase):
    def test_only_a_real_true_counts(self):
        self.assertEqual(ho.source({"disableAllHooks": True}, None), ho.USER)
        for v in (False, "true", 1, None):
            self.assertIsNone(ho.source({"disableAllHooks": v}, None), v)
        self.assertIsNone(ho.source(None, None))

    def test_the_organization_is_named_first(self):
        on = {"disableAllHooks": True}
        self.assertEqual(ho.source(on, on), ho.ORGANIZATION)
        self.assertEqual(ho.source(on, {"disableAllHooks": False}), ho.USER)


class Fix(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.path = os.path.join(self.dir.name, "settings.json")
        self.none = os.path.join(self.dir.name, "none.json")

    def write(self, text):
        with open(self.path, "w", encoding="utf-8") as f:
            f.write(text)

    def test_removes_the_switch_and_keeps_the_rest_in_order(self):
        self.write('{"model": "opus", "disableAllHooks": true, "hooks": {"Stop": []}}')
        self.assertEqual(ho.current(self.path, self.none), ho.USER)
        ho.turn_on(self.path)
        self.assertIsNone(ho.current(self.path, self.none))
        with open(self.path, encoding="utf-8") as f:
            self.assertEqual(list(json.load(f).items()), [("model", "opus"), ("hooks", {"Stop": []})])
        self.assertEqual(os.listdir(self.dir.name), ["settings.json"])

    @unittest.skipIf(os.name == "nt", "POSIX file modes")
    def test_a_private_file_stays_private(self):
        self.write('{"disableAllHooks": true}')
        os.chmod(self.path, 0o600)
        ho.turn_on(self.path)
        self.assertEqual(os.stat(self.path).st_mode & 0o777, 0o600)

    def test_the_install_button_clears_the_switch(self):
        self.write('{"disableAllHooks": true, "model": "opus"}')
        self.assertEqual(ho.install_and_turn_on(lambda: self.path), self.path)
        self.assertIsNone(ho.current(self.path, self.none))

    def test_a_broken_or_missing_file_is_left_alone(self):
        ho.turn_on(self.path)
        self.assertFalse(os.path.exists(self.path))
        self.write("{ nope")
        with self.assertRaises(ValueError):
            ho.turn_on(self.path)
        with open(self.path, encoding="utf-8") as f:
            self.assertEqual(f.read(), "{ nope")


class Warning(unittest.TestCase):
    def test_the_settings_note(self):
        self.assertEqual(ho.note(None), "")
        self.assertIn("Reinstall", ho.note(ho.USER))
        self.assertNotIn("Reinstall", ho.note(ho.ORGANIZATION))

    def test_each_source_says_what_can_be_done(self):
        self.assertIsNone(ho.warning(None, "claudenotch"))
        self.assertIn("claudenotch --enable-hooks", ho.warning(ho.USER, "claudenotch"))
        self.assertNotIn("--enable-hooks", ho.warning(ho.ORGANIZATION, "claudenotch"))


if __name__ == "__main__":
    unittest.main()
