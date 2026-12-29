import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from claudenotch_win import winutil  # noqa: E402


class FullscreenTests(unittest.TestCase):
    def test_fullscreen_states_hide_the_pill(self):
        for state, hidden in ((winutil.QUNS_BUSY, True), (winutil.QUNS_RUNNING_D3D_FULL_SCREEN, True),
                              (winutil.QUNS_PRESENTATION_MODE, True), (winutil.QUNS_ACCEPTS_NOTIFICATIONS, False),
                              (winutil.QUNS_QUIET_TIME, False)):
            with mock.patch.object(winutil, "notification_state", return_value=state):
                self.assertEqual(winutil.fullscreen_in_front(), hidden, state)

    @unittest.skipIf(sys.platform == "win32", "checks the off-Windows fallbacks")
    def test_off_windows_everything_is_a_no_op(self):
        winutil.set_no_activate(123)
        winutil.keep_topmost(123)
        self.assertEqual(winutil.foreground_window(), 0)
        self.assertFalse(winutil.fullscreen_in_front())
        self.assertFalse(winutil.system_uses_light_theme())
        self.assertFalse(winutil.window_under_notch(123))


class ForegroundTests(unittest.TestCase):
    def fake_user32(self, foreground=4242, iconic=False, valid=True):
        user32 = mock.Mock()
        user32.IsWindow.return_value = valid
        user32.IsIconic.return_value = iconic
        user32.GetForegroundWindow.return_value = foreground
        return user32

    def test_restores_a_minimized_window_before_activation(self):
        user32 = self.fake_user32(iconic=True)
        with mock.patch.object(winutil, "ON_WINDOWS", True), \
                mock.patch.object(winutil, "_user32", user32, create=True):
            self.assertTrue(winutil.set_foreground(4242))
        user32.ShowWindow.assert_called_once_with(4242, winutil.SW_RESTORE)
        user32.SetForegroundWindow.assert_called_once_with(4242)

    def test_activates_an_already_open_window_without_restoring_it(self):
        user32 = self.fake_user32()
        with mock.patch.object(winutil, "ON_WINDOWS", True), \
                mock.patch.object(winutil, "_user32", user32, create=True):
            self.assertTrue(winutil.set_foreground(4242))
        user32.ShowWindow.assert_not_called()
        user32.SetForegroundWindow.assert_called_once_with(4242)

    def test_waits_briefly_for_a_delayed_foreground_switch(self):
        user32 = self.fake_user32(foreground=9000)
        calls = 0

        def foreground():
            nonlocal calls
            calls += 1
            return 9000 if calls < 3 else 4242

        user32.GetForegroundWindow.side_effect = foreground
        with mock.patch.object(winutil, "ON_WINDOWS", True), \
                mock.patch.object(winutil, "_user32", user32, create=True):
            self.assertTrue(winutil.set_foreground(4242))
        self.assertGreaterEqual(calls, 3)

    def test_rejects_an_invalid_or_unavailable_window_handle(self):
        user32 = self.fake_user32(valid=False)
        with mock.patch.object(winutil, "ON_WINDOWS", True), \
                mock.patch.object(winutil, "_user32", user32, create=True):
            self.assertFalse(winutil.set_foreground(4242))
            self.assertFalse(winutil.set_foreground(0))
        user32.SetForegroundWindow.assert_not_called()

    def test_reports_when_windows_does_not_activate_the_window(self):
        user32 = self.fake_user32(foreground=9000)
        user32.SetForegroundWindow.return_value = False
        with mock.patch.object(winutil, "ON_WINDOWS", True), \
                mock.patch.object(winutil, "_user32", user32, create=True):
            self.assertFalse(winutil.set_foreground(4242))
        user32.SetForegroundWindow.assert_called_once_with(4242)


class ClickThroughTests(unittest.TestCase):
    def test_sets_and_clears_transparent_on_a_layered_window(self):
        base = winutil.WS_EX_LAYERED | winutil.WS_EX_TOOLWINDOW | winutil.WS_EX_NOACTIVATE
        on = winutil.click_through_style(base, True)
        self.assertEqual(on, base | winutil.WS_EX_TRANSPARENT)
        self.assertEqual(winutil.click_through_style(on, False), base)

    def test_never_touches_a_window_that_is_not_layered(self):
        self.assertEqual(winutil.click_through_style(winutil.WS_EX_TOOLWINDOW, True), winutil.WS_EX_TOOLWINDOW)

    def test_no_window_is_a_no_op(self):
        self.assertFalse(winutil.set_click_through(0, True))


class UnderNotchTests(unittest.TestCase):
    ZONE = (790, 0, 340, 44)
    MAXED = (0, 0, 1920, 1040)

    def test_a_maximized_browser_is_under_the_notch(self):
        self.assertTrue(winutil.under_notch([("Chrome_WidgetWin_1", 0, self.MAXED)], self.ZONE))

    def test_the_desktop_and_taskbar_are_not(self):
        for cls in ("Progman", "WorkerW", "Shell_TrayWnd"):
            self.assertFalse(winutil.under_notch([(cls, 0, self.MAXED)], self.ZONE), cls)
        self.assertFalse(winutil.under_notch([], self.ZONE))

    def test_the_top_overlapping_window_decides(self):
        wins = [("Small", 0, (0, 300, 400, 300)),            # not over the notch
                ("Chrome_WidgetWin_1", 0, self.MAXED),
                ("Progman", 0, self.MAXED)]
        self.assertTrue(winutil.under_notch(wins, self.ZONE))
        self.assertFalse(winutil.under_notch([("Progman", 0, self.MAXED), ("Chrome_WidgetWin_1", 0, self.MAXED)],
                                             self.ZONE))

    def test_tool_windows_and_click_through_overlays_are_looked_past(self):
        wins = [("Overlay", winutil.WS_EX_TOOLWINDOW, self.MAXED),
                ("Ghost", winutil.WS_EX_TRANSPARENT | winutil.WS_EX_LAYERED, self.MAXED),
                ("Progman", 0, self.MAXED)]
        self.assertFalse(winutil.under_notch(wins, self.ZONE))
        wins[2] = ("Chrome_WidgetWin_1", 0, self.MAXED)
        self.assertTrue(winutil.under_notch(wins, self.ZONE))

    def test_no_window_handle_means_nothing_under(self):
        self.assertFalse(winutil.window_under_notch(0))


if __name__ == "__main__":
    unittest.main()
