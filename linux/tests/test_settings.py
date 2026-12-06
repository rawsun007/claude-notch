import json
import os
import sys
import stat
import tempfile
import unittest
from unittest import mock

from claudenotch import settings


class SettingsTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.env = mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": self.tmp.name, "APPDATA": self.tmp.name})
        self.env.start()

    def tearDown(self):
        self.env.stop()
        self.tmp.cleanup()

    def test_desktop_notifications_are_off_by_default(self):
        self.assertFalse(settings.load().desktop_notifications)

    def test_round_trip_and_permissions(self):
        store = settings.Store()
        store.update(desktop_notifications=True, greeting=False)
        again = settings.load()
        self.assertTrue(again.desktop_notifications)
        self.assertFalse(again.greeting)
        if sys.platform != "win32":   # no POSIX modes on Windows; the profile ACL protects it
            self.assertEqual(stat.S_IMODE(os.stat(settings.path()).st_mode), 0o600)

    def test_a_bad_file_never_stops_the_app(self):
        os.makedirs(os.path.dirname(settings.path()), exist_ok=True)
        for content in ("{ not json", "[]", json.dumps({"greeting": "yes", "unknown": 1})):
            with open(settings.path(), "w") as f:
                f.write(content)
            s = settings.load()
            self.assertTrue(s.greeting)
            self.assertFalse(s.desktop_notifications)

    def test_listeners_hear_changes(self):
        store, heard = settings.Store(persist=False), []
        store.subscribe(lambda s: heard.append(s.toasts))
        store.update(toasts=False)
        self.assertEqual(heard, [False])
        with self.assertRaises(KeyError):
            store.update(no_such_setting=True)


class WindowsFieldTests(unittest.TestCase):
    def test_an_unknown_position_falls_back_to_top(self):
        import json
        import os
        import tempfile
        from unittest import mock
        from claudenotch import settings
        with tempfile.TemporaryDirectory() as d, mock.patch.object(settings, "path",
                                                                   return_value=os.path.join(d, "s.json")):
            with open(os.path.join(d, "s.json"), "w") as f:
                json.dump({"position": "middle", "show_pill": False}, f)
            v = settings.load()
            self.assertEqual(v.position, "top")
            self.assertFalse(v.show_pill)
            self.assertTrue(v.hide_in_fullscreen)


if __name__ == "__main__":
    unittest.main()


class StepAsideSettingsTests(unittest.TestCase):
    def test_step_aside_and_push_to_open_are_on_by_default_and_persist(self):
        import tempfile
        from unittest import mock
        from claudenotch import settings
        with tempfile.TemporaryDirectory() as d,                 mock.patch.object(settings, "path", lambda: os.path.join(d, "settings.json")):
            s = settings.load()
            self.assertTrue(s.step_aside)
            self.assertTrue(s.push_to_open)
            settings.Store().update(step_aside=False, push_to_open=False)
            again = settings.load()
            self.assertFalse(again.step_aside)
            self.assertFalse(again.push_to_open)

    def test_a_wrong_type_falls_back_to_on(self):
        import json
        import tempfile
        from unittest import mock
        from claudenotch import settings
        with tempfile.TemporaryDirectory() as d,                 mock.patch.object(settings, "path", lambda: os.path.join(d, "settings.json")):
            with open(os.path.join(d, "settings.json"), "w") as f:
                json.dump({"step_aside": "no", "push_to_open": 0}, f)
            s = settings.load()
            self.assertTrue(s.step_aside)
            self.assertTrue(s.push_to_open)


class DestructiveSettingsTests(unittest.TestCase):
    def test_hello_on_and_skip_off_by_default_and_they_persist(self):
        import tempfile
        from unittest import mock
        from claudenotch import settings
        with tempfile.TemporaryDirectory() as d, \
                mock.patch.object(settings, "path", lambda: os.path.join(d, "settings.json")):
            s = settings.load()
            self.assertTrue(s.require_hello)
            self.assertFalse(s.skip_destructive_confirm)
            store = settings.Store()
            store.update(require_hello=False, skip_destructive_confirm=True)
            again = settings.load()
            self.assertFalse(again.require_hello)
            self.assertTrue(again.skip_destructive_confirm)
