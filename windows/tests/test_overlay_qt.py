"""Smoke test of the real Qt overlay, offscreen: every view builds, the
buttons answer the hook, and the dangerous two-click rule holds. Skipped
where PySide6 is not installed."""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

try:
    from PySide6.QtWidgets import QApplication
    HAVE_QT = True
except ImportError:
    HAVE_QT = False

from claudenotch import protocol  # noqa: E402
from claudenotch.state import AllowRule, AppState, PermissionCard, QuestionCard  # noqa: E402


@unittest.skipUnless(HAVE_QT, "needs PySide6")
class OverlayTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication([])

    def setUp(self):
        from claudenotch_win.overlay import Overlay
        self.state = AppState(persist=False)
        self.overlay = Overlay(self.state)
        self.app.processEvents()

    def tearDown(self):
        self.overlay.close()
        self.overlay.deleteLater()
        self.app.processEvents()

    def perm(self, command="npm test", tool="PowerShell"):
        got = []
        card = PermissionCard(tool, {"command": command}, "C:\\Users\\a\\proj", protocol.PERMISSION, "s1",
                              resolve=lambda d, r: got.append(d))
        self.state.enqueue_permission(card)
        self.app.processEvents()
        return card, got

    def test_the_closed_notch_shows(self):
        self.assertEqual(self.overlay._view, "pill")
        self.assertTrue(self.overlay.isVisible())
        self.assertEqual(self.overlay._sizer.size, (200, 28))

    def step_aside(self, under=True):
        self.overlay.window_under = under
        self.overlay._retarget(animate=False)
        self.app.processEvents()

    def test_the_pill_shrinks_to_a_line_over_a_window(self):
        self.step_aside()
        self.assertTrue(self.overlay.stepped_aside)
        self.assertEqual(self.overlay._sizer.size, (120, 4))
        self.overlay.grab()                         # the line paints
        self.step_aside(False)
        self.assertFalse(self.overlay.stepped_aside)
        self.assertEqual(self.overlay._sizer.size, (200, 28))

    def poll_at(self, x, y, now):
        from unittest import mock
        from PySide6.QtCore import QPoint
        o = self.overlay
        with mock.patch("claudenotch_win.overlay.QCursor.pos", return_value=QPoint(x, y)), \
                mock.patch("claudenotch_win.overlay.time.monotonic", return_value=now), \
                mock.patch.object(type(o), "_screen_rect", lambda _s: (0, 0, 1920, 1040)):
            o._poll_hover()
        self.app.processEvents()

    def test_stepped_aside_passing_over_does_not_open_but_a_rest_at_the_edge_does(self):
        o = self.overlay
        self.step_aside()
        self.poll_at(960, 12, 100.0)                # over a tab, in the old trigger zone
        self.poll_at(960, 12, 101.0)
        self.assertFalse(o.hovering)
        self.poll_at(960, 0, 102.0)                 # against the top edge...
        self.assertFalse(o.hovering)
        self.poll_at(960, 0, 102.5)                 # ...for 0.4 s
        self.assertTrue(o.hovering)
        self.assertFalse(o.stepped_aside)           # the card is out, not the line

    def test_push_to_open_off_hovers_as_before(self):
        from claudenotch.settings import Store
        store = Store(persist=False)
        store.update(push_to_open=False)
        self.overlay.store = store
        self.step_aside()
        self.poll_at(960, 12, 100.0)
        self.assertTrue(self.overlay.hovering)

    def test_not_stepped_aside_hover_opens_at_once(self):
        self.poll_at(960, 12, 100.0)
        self.assertTrue(self.overlay.hovering)

    def test_a_card_that_needs_an_answer_never_steps_aside(self):
        self.step_aside()
        self.perm()
        self.assertEqual(self.overlay._view, "perm")
        self.assertFalse(self.overlay.stepped_aside)
        self.assertGreater(self.overlay._sizer.target[1], 100)

    def test_allow_answers_the_hook(self):
        card, got = self.perm()
        self.assertEqual(self.overlay._view, "perm")
        self.assertIn("always", self.overlay.buttons)
        self.overlay.buttons["allow"].click()
        self.app.processEvents()
        self.assertEqual(got, ["allow"])
        self.assertEqual(self.overlay._view, "pill")

    def test_deny(self):
        card, got = self.perm()
        self.overlay.buttons["deny"].click()
        self.assertEqual(got, ["deny"])

    def test_dangerous_needs_a_hold_and_has_no_always_allow(self):
        from claudenotch_win.notchwidgets import HoldToConfirmButton
        card, got = self.perm(r"Remove-Item C:\proj -Recurse -Force")
        self.assertTrue(card.dangers)
        self.assertNotIn("always", self.overlay.buttons)
        hold = self.overlay.buttons["allow"]
        self.assertIsInstance(hold, HoldToConfirmButton)
        # Return never allows a dangerous call; only the hold does.
        self.overlay._allow_current()
        self.assertEqual(got, [])
        hold.confirmed.emit()
        self.app.processEvents()
        self.assertEqual(got, ["allow"])

    def test_always_allow_whole_tool_from_the_card(self):
        from claudenotch_win.notchcards import PermissionCardView
        card, got = self.perm("npm run lint")
        self.overlay._content.findChild(PermissionCardView).decided.emit("allow", "tool")
        self.assertEqual(got, ["allow"])
        self.assertIn(AllowRule("PowerShell", ""), self.state.rules)

    def test_allow_all_answers_the_queue(self):
        _, got1 = self.perm("npm test")
        _, got2 = self.perm("npm run build")
        self.assertIn("allow_all", self.overlay.buttons)
        self.overlay.buttons["allow_all"].click()
        self.app.processEvents()
        self.assertEqual((got1, got2), (["allow"], ["allow"]))

    def test_payload_text_is_never_rendered_as_html(self):
        from PySide6.QtCore import Qt
        from PySide6.QtWidgets import QLabel
        from claudenotch_win.notchwidgets import Text
        self.perm("<b>bold</b><img src=x>")
        texts = [t.text() for t in self.overlay.findChildren(Text)]
        self.assertTrue(any("<b>bold</b>" in t for t in texts))
        labels = self.overlay.findChildren(QLabel)
        self.assertTrue(all(lbl.textFormat() == Qt.PlainText for lbl in labels))

    def test_the_card_grows_out_of_the_notch(self):
        self.perm()
        self.assertEqual(self.overlay._sizer.target[0], 620)
        self.overlay._sizer.tick(10.0 + self.overlay._now())
        w, h = self.overlay._sizer.size
        self.assertEqual(w, 620)
        self.assertGreaterEqual(h, 24 + 152)

    def test_question_card_sends_the_picked_option(self):
        got = []
        q = protocol.Question("Pick", "Which one?", False, [("Alpha", "first"), ("Beta", "")])
        self.state.enqueue_question(QuestionCard([q], "C:\\proj", "s1", resolve=lambda a: got.append(a)))
        self.app.processEvents()
        self.assertEqual(self.overlay._view, "question")
        self.overlay.buttons["q0o1"].setChecked(True)
        self.overlay.buttons["send"].click()
        self.assertEqual(got, [[["Beta"]]])

    def test_session_list_on_hover(self):
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s1",
                                 "cwd": "C:\\Users\\a\\proj", "prompt": "fix the build"})
        self.overlay.hovering = True
        self.overlay.render()
        self.assertEqual(self.overlay._view, "sessions")

    def test_toast_then_pill(self):
        self.state.greet(version="0.45.0")
        self.app.processEvents()
        self.assertEqual(self.overlay._view, "toast")


    def test_done_card_waits_until_done(self):
        self.state.handle_event({"hook_event_name": "Stop", "session_id": "s1", "cwd": "C:/w/proj"})
        self.app.processEvents()
        self.assertEqual(self.overlay._view, "toast")
        self.assertIn("dismiss", self.overlay.buttons)
        self.state.toasts[0].created -= 60          # long past the hello's few seconds
        self.overlay._tick()
        self.assertEqual(len(self.state.toasts), 1)
        self.overlay.buttons["dismiss"].click()
        self.app.processEvents()
        self.assertEqual(self.state.toasts, [])
        self.assertEqual(self.overlay._view, "pill")

    def test_open_ide_brings_back_the_window_that_was_in_front(self):
        from unittest import mock
        from claudenotch_win import winutil
        self.overlay._last_foreign = 4242
        with mock.patch.object(winutil, "foreground_window", return_value=0), \
                mock.patch.object(winutil, "is_window", return_value=True), \
                mock.patch.object(winutil, "set_foreground", return_value=True) as fg:
            self.state.handle_event({"hook_event_name": "Notification", "message": "Claude needs input"})
            self.app.processEvents()
            self.overlay.buttons["open"].click()
        fg.assert_called_once_with(4242)
        self.assertEqual(self.state.toasts, [])

    def test_open_ide_prefers_the_saved_window_over_the_last_foreign_window(self):
        from unittest import mock
        from claudenotch_win import winutil
        self.overlay._last_foreign = 9000
        with mock.patch.object(winutil, "foreground_window", return_value=4242), \
                mock.patch.object(winutil, "is_window", return_value=True), \
                mock.patch.object(winutil, "set_foreground", return_value=True) as fg:
            self.state.handle_event({"hook_event_name": "Notification", "message": "Claude needs input"})
            self.app.processEvents()
            self.overlay.buttons["open"].click()
        fg.assert_called_once_with(4242)
        self.assertEqual(self.state.toasts, [])

    def test_open_ide_uses_last_foreign_if_the_saved_window_is_gone(self):
        from unittest import mock
        from claudenotch_win import winutil
        self.overlay._last_foreign = 9000
        with mock.patch.object(winutil, "foreground_window", return_value=4242), \
                mock.patch.object(winutil, "is_window", side_effect=lambda hwnd: hwnd == 9000), \
                mock.patch.object(winutil, "set_foreground", return_value=True) as fg:
            self.state.handle_event({"hook_event_name": "Notification", "message": "Claude needs input"})
            self.app.processEvents()
            self.overlay.buttons["open"].click()
        fg.assert_called_once_with(9000)
        self.assertEqual(self.state.toasts, [])

    def test_open_ide_keeps_the_notice_and_shows_feedback_when_activation_fails(self):
        from unittest import mock
        from claudenotch_win import winutil
        self.overlay._last_foreign = 9000
        with mock.patch.object(winutil, "foreground_window", return_value=4242), \
                mock.patch.object(winutil, "is_window", return_value=True), \
                mock.patch.object(winutil, "set_foreground", return_value=False) as fg:
            self.state.handle_event({"hook_event_name": "Notification", "message": "Claude needs input"})
            self.app.processEvents()
            button = self.overlay.buttons["open"]
            button.click()
        fg.assert_called_once_with(4242)
        self.assertEqual(len(self.state.toasts), 1)
        self.assertEqual(self.overlay._view, "toast")
        self.assertEqual(button.text(), "Focus failed")
        self.assertIn("taskbar", button.toolTip())

    def test_a_question_waits_ahead_of_a_permission(self):
        self.perm()
        q = protocol.Question("", "Which one?", False, [("Alpha", ""), ("Beta", "")])
        self.state.enqueue_question(QuestionCard([q], "C:/proj", "s1"))
        self.app.processEvents()
        self.assertEqual(self.overlay._view, "question")

    def test_question_free_text_replaces_a_single_pick(self):
        from claudenotch_win.notchcards import QuestionCardView
        got = []
        q = protocol.Question("", "Which one?", False, [("Alpha", ""), ("Beta", "")])
        self.state.enqueue_question(QuestionCard([q], "C:/proj", "s1", resolve=lambda a: got.append(a)))
        self.app.processEvents()
        view_ = self.overlay._content.findChild(QuestionCardView)
        self.overlay.buttons["q0o0"].setChecked(True)
        view_.others[0].edit.setText("Gamma")
        self.overlay.buttons["send"].click()
        self.assertEqual(got, [[["Gamma"]]])

    def test_the_session_list_needs_two_sessions(self):
        from claudenotch_win.notchcards import IdleCardView
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": "C:/w/one",
                                 "prompt": "a"})
        self.overlay.hovering = True
        self.overlay.render()
        self.assertIsNone(self.overlay._content.findChild(IdleCardView).list_view)
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s2", "cwd": "C:/w/two",
                                 "prompt": "b"})
        self.overlay.render()
        card = self.overlay._content.findChild(IdleCardView)
        self.assertIsNotNone(card.list_view)
        self.assertEqual(len(card.list_view.rows), 1)          # the top session is the header

    def _with_settings(self, **values):
        from types import SimpleNamespace
        defaults = dict(auto_approve=False, auto_approve_scope="everything", auto_approve_dangerous="ask",
                        enforce_budget=False, daily_cost_cap=0.0, session_cost_cap=0.0, limit_warnings=True,
                        keep_open=False, hide_from_capture=False,
                        require_hello=True, skip_destructive_confirm=False, hover_sessions=True, toasts=True,
                        position="top", show_pill=True, hide_in_fullscreen=True)
        defaults.update(values)
        self.overlay.store = SimpleNamespace(value=SimpleNamespace(**defaults), update=lambda **kw: None)

    def test_auto_approve_allows_and_shows_the_auto_allowed_card(self):
        from claudenotch_win.notchcards import AutoInfoCardView
        self._with_settings(auto_approve=True)
        _, got = self.perm("npm test")
        self.assertEqual(got, ["allow"])
        self.assertEqual(self.overlay._view, "auto")
        self.assertIsNotNone(self.overlay._content.findChild(AutoInfoCardView))
        self.state.auto_info_at -= 10                 # past its four seconds
        self.overlay._tick()
        self.app.processEvents()
        self.assertEqual(self.overlay._view, "pill")

    def test_destructive_waits_unless_approve_them_too(self):
        self._with_settings(auto_approve=True)
        _, got = self.perm(r"Remove-Item C:\proj -Recurse -Force")
        self.assertEqual(got, [])
        self.assertEqual(self.overlay._view, "perm")
        self.state.resolve_permission(self.state.permissions[0].id, "deny")
        self._with_settings(auto_approve=True, auto_approve_dangerous="allow")
        _, got = self.perm(r"Remove-Item C:\proj -Recurse -Force")
        self.assertEqual(got, ["allow"])

    def test_scope_commands_leaves_edits_to_the_card(self):
        self._with_settings(auto_approve=True, auto_approve_scope="commands")
        _, got = self.perm("npm test")
        self.assertEqual(got, ["allow"])
        got2 = []
        self.state.enqueue_permission(PermissionCard("Edit", {"file_path": "C:/a.py", "old_string": "a",
                                                              "new_string": "b"}, "C:/p", protocol.PERMISSION,
                                                     "s1", resolve=lambda d, r: got2.append(d)))
        self.assertEqual(got2, [])

    def test_over_budget_holds_the_card_and_raise_saves_the_next_cap(self):
        from types import SimpleNamespace
        saved = {}
        self._with_settings(auto_approve=True, enforce_budget=True, session_cost_cap=5.0, daily_cost_cap=0.0)
        self.overlay.store.update = lambda **kw: saved.update(kw)
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": "C:/p",
                                 "prompt": "x"})
        self.state.sessions["s1"].cost_usd = 6.2
        _, got = self.perm("npm test")
        self.assertEqual(got, [])                      # Auto-Approve does not answer it
        self.assertIn("raise", self.overlay.buttons)
        self.assertEqual(self.overlay.buttons["raise"].label, "Raise to $10.00")
        self.overlay.buttons["raise"].click()
        self.app.processEvents()
        self.assertEqual(got, ["allow"])
        self.assertEqual(saved, {"session_cost_cap": 10.0})

    def test_sounds_for_a_card_and_for_your_answer(self):
        from unittest import mock
        from claudenotch_win import soundplay
        self._with_settings(sound_muted=False, per_tool_sounds=True, alert_sound="A", sound_events={},
                            sound_tools={"bash": "SHELL"})
        with mock.patch.object(soundplay, "play") as play:
            self.perm("npm test", tool="Bash")
            self.overlay.buttons["deny"].click()
            self.app.processEvents()
        names = [c.args[0] for c in play.call_args_list]
        self.assertEqual(names[0], "SHELL")                       # the per-tool prompt sound
        self.assertIn("Pop", names)                               # dismissed, as on the Mac

    def test_muted_plays_nothing(self):
        from unittest import mock
        from claudenotch_win import soundplay
        self._with_settings(sound_muted=True, per_tool_sounds=False, alert_sound="A", sound_events={},
                            sound_tools={})
        with mock.patch.object(soundplay, "play") as play:
            self.perm("npm test")
        self.assertTrue(all(c.args[0] is None for c in play.call_args_list))

    def test_pet_limbs_follow_the_rig(self):
        from PySide6.QtGui import QColor, QImage, QPainter
        from claudenotch_win import notchwidgets as nw, petengine as pe

        def shot(rig):
            img = QImage(64, 64, QImage.Format_ARGB32)
            img.fill(QColor(0, 0, 0, 0))
            p = QPainter(img)
            nw.draw_pet(p, 32, 32, 64, None, rig=rig)
            p.end()
            return img

        still = shot(pe.rig("peek", 0.5, 1.0))
        up = shot(pe.rig("celebrate", 1 / 6, 0.0))           # arms at 70 degrees
        asleep = shot(pe.rig("sleep", 0.5, 10.0))
        # Arms up: coral beside the head (grid x 1, y 6.5), none there at rest.
        self.assertEqual(still.pixelColor(6, 26).alpha(), 0)
        self.assertGreater(up.pixelColor(6, 26).alpha(), 0)
        # Asleep: legs tucked away, eyes nearly shut.
        self.assertEqual(asleep.pixelColor(13, 49).alpha(), 0)
        self.assertGreater(still.pixelColor(13, 49).alpha(), 0)
        self.assertNotEqual(asleep.pixelColor(18, 21), still.pixelColor(18, 21))

    def test_pet_badges_show_only_with_pet_mode(self):
        from claudenotch_win import notchwidgets as nw
        for on in (False, True):
            self._with_settings(pet_enabled=on)
            self.perm(r"Remove-Item -Recurse -Force C:\proj")
            self.app.processEvents()
            self.assertEqual(bool(self.overlay.findChildren(nw.PetBadge)), on)

    def test_pet_badge_dances_and_follows_its_slot(self):
        from PySide6.QtWidgets import QVBoxLayout, QWidget
        from claudenotch_win import notchwidgets as nw
        host = QWidget()
        host.resize(200, 120)
        card = QWidget(host)
        card.setGeometry(40, 30, 100, 60)
        slot = nw.pet_badge_slot(card, 32, loop=3.4, dance=True)
        QVBoxLayout(card).addWidget(slot)
        host.show()
        badge = slot.badge
        badge._tick()
        self.assertIs(badge.parentWidget(), host)            # not clipped by the card
        self.assertTrue(badge.geometry().contains(slot.mapTo(host, slot.rect().center())))
        _, _, dy, pose = badge.frame(3.4 * 0.9)              # the jump
        self.assertLess(dy, 0)
        card.deleteLater()
        self.app.processEvents()
        from PySide6.QtCore import QCoreApplication, QEvent
        for _ in range(2):                                    # the card, then its badge
            QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)
            self.app.processEvents()
        self.assertFalse(host.findChildren(nw.PetBadge))
        host.close()

    def test_a_card_too_late_to_answer_only_dismisses(self):
        card, got = self.perm("npm test")
        self.state.drop_permission(card.id)
        self.app.processEvents()
        self.overlay.render()
        self.app.processEvents()
        self.assertEqual(set(self.overlay.buttons), {"dismiss"})
        self.overlay.buttons["dismiss"].click()
        self.app.processEvents()
        self.assertEqual((self.state.permissions, got, self.state.rules), ([], [], []))

    def test_allowed_n_times_beside_always_allow(self):
        for _ in range(3):
            card, _ = self.perm("npm test")
            self.overlay.buttons["allow"].click()
            self.app.processEvents()
        card, _ = self.perm("npm test")
        self.overlay.render()
        self.app.processEvents()
        from claudenotch_win import notchwidgets as nw
        texts = [t._text for t in self.overlay.findChildren(nw.Text)]
        self.assertIn("allowed 3 times", texts)

    def test_dropping_a_folder_starts_claude_there_once(self):
        import tempfile
        from unittest import mock
        from PySide6.QtCore import QMimeData, QPointF, Qt, QUrl
        from PySide6.QtGui import QDropEvent
        from claudenotch_win import terminal
        with tempfile.TemporaryDirectory() as d, mock.patch.object(terminal, "launch") as launch:
            mime = QMimeData()
            mime.setUrls([QUrl.fromLocalFile(d)])
            for _ in range(2):                               # delivered twice: one terminal
                ev = QDropEvent(QPointF(10, 10), Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier)
                self.overlay.dropEvent(ev)
            launch.assert_called_once()
            self.assertEqual(launch.call_args.args[0], os.path.abspath(d))

    def test_the_history_drawer(self):
        from unittest import mock
        from claudenotch_win import terminal, view
        self.state.archive.note_turn("abc", os.getcwd(), "claude-notch", prompt="Port the drawer")
        self.state.history.append({"at": 1.0, "what": "denied", "title": "Run PowerShell",
                                   "detail": "git push --force", "project": "api"})
        self.state.history.append({"at": 2.0, "what": "allowed", "title": "Run PowerShell",
                                   "detail": "npm test", "project": "claude-notch"})
        self.overlay.open_history()
        self.app.processEvents()
        d = self.overlay._history_view
        self.assertEqual(self.overlay._view, view.HISTORY)
        self.assertEqual(d.rows, 1)                                  # one session
        d.set_tab("events")
        self.assertEqual(d.rows, 2)
        d.set_filter("denied")
        self.assertEqual((d.rows, d.count_label._text), (1, "1 of 2"))
        d.set_filter("all")
        d.search.setText("NPM")
        self.assertEqual(d.rows, 1)
        # It stays open whatever the pointer does, until Close.
        self.overlay.hovering = False
        self.overlay.render()
        self.assertEqual(self.overlay._view, view.HISTORY)
        d.set_tab("sessions")
        d.search.clear()
        with mock.patch.object(terminal, "launch") as launch:
            d.resume.emit(os.getcwd(), "abc")
            launch.assert_called_once_with(os.getcwd(), "abc")
        self.assertFalse(self.overlay.history_open)                  # Resume closes it
        self.overlay.open_history()
        self.app.processEvents()
        self.overlay._history_view.clear.emit("events")
        self.assertEqual(self.state.history, [])
        self.overlay.buttons["close"].click()
        self.app.processEvents()
        self.assertNotEqual(self.overlay._view, view.HISTORY)

    def test_the_clock_on_the_open_card_opens_history(self):
        from claudenotch_win.notchcards import IdleCardView
        card = IdleCardView([])
        got = []
        card.history.connect(lambda: got.append(1))
        from PySide6.QtCore import QPointF, Qt
        from PySide6.QtGui import QMouseEvent
        from PySide6.QtCore import QEvent
        ev = QMouseEvent(QEvent.MouseButtonRelease, QPointF(2, 2), QPointF(2, 2), Qt.LeftButton, Qt.NoButton,
                         Qt.NoModifier)
        card.history_button.mouseReleaseEvent(ev)
        self.assertEqual(got, [1])

    def test_deny_with_a_reason(self):
        from claudenotch_win import view
        card, got = self.perm("npm publish")
        self.overlay.buttons["deny_reason"].click()
        self.app.processEvents()
        self.assertEqual(self.overlay._view, view.COMPOSE)
        self.overlay._compose_view.edit.setPlainText("Run the tests first,\nthen ask again")
        reasons = []
        card.resolve = lambda d, r: reasons.append((d, r))
        self.overlay.buttons["send"].click()
        self.app.processEvents()
        self.assertEqual(reasons, [("deny", "Run the tests first, then ask again")])
        self.assertNotEqual(self.overlay._view, view.COMPOSE)

    def test_reply_goes_to_the_project_when_its_terminal_is_gone(self):
        from unittest import mock
        from claudenotch_win import terminal, typer, view
        self.state.handle_event({"hook_event_name": "Stop", "session_id": "s9", "cwd": os.getcwd()})
        self.app.processEvents()
        self.overlay.render()
        # The terminal is gone: no window counts as one, not even the console
        # this suite runs in, which would otherwise rightly get the reply.
        with mock.patch.object(typer, "usable", return_value=False):
            self.overlay.buttons["reply"].click()
            self.app.processEvents()
        self.assertEqual(self.overlay._view, view.COMPOSE)
        self.assertEqual(self.overlay.compose["project"], os.getcwd())
        self.overlay._compose_view.edit.setPlainText("now add tests")
        with mock.patch.object(terminal, "launch", return_value=True) as launch:
            self.overlay.buttons["send"].click()
            launch.assert_called_once_with(os.getcwd(), message="now add tests")
        self.assertIsNone(self.overlay.compose)
        self.assertEqual(self.state.toasts, [])                     # the done card it answered is gone

    def test_compose_without_a_terminal_says_so_and_keeps_the_text(self):
        from claudenotch_win import view
        self.overlay._originators.clear()
        self.overlay._last_foreign = 0
        self.overlay.begin_compose()
        self.app.processEvents()
        self.overlay._compose_view.edit.setPlainText("hello")
        self.overlay.buttons["send"].click()
        self.app.processEvents()
        self.assertEqual(self.overlay._view, view.COMPOSE)
        self.assertIn("No terminal found", self.overlay._compose_view.error.text())
        self.assertEqual(self.overlay._compose_view.text(), "hello")
        from PySide6.QtCore import QEvent, Qt
        from PySide6.QtGui import QKeyEvent
        self.overlay._compose_view.eventFilter(self.overlay._compose_view.edit,
                                              QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier))
        self.app.processEvents()
        self.assertIsNone(self.overlay.compose)

    def test_the_full_reply(self):
        from claudenotch_win import view
        from PySide6.QtCore import QEvent, Qt
        from PySide6.QtGui import QKeyEvent
        reply = "# Done\n\nI fixed **two** bugs.\n\n- one\n- two\n\n```python\nprint('ok')\n```"
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": os.getcwd(),
                                 "prompt": "go"})
        self.state.handle_event({"hook_event_name": "Stop", "session_id": "s1", "cwd": os.getcwd(),
                                 "last_assistant_message": reply})
        self.state.toasts = []
        self.overlay.show_sessions(30)
        self.app.processEvents()
        from claudenotch_win.notchcards import IdleCardView
        idle = self.overlay.findChildren(IdleCardView)[0]
        self.assertIsNotNone(idle.expand_button)
        idle.expand.emit()
        self.app.processEvents()
        self.assertEqual(self.overlay._view, view.DETAIL)
        d = self.overlay._detail_view
        self.assertEqual([b.kind for b in d.blocks][:3], ["heading", "blank", "paragraph"])
        d.buttons["copy"].click()
        self.assertEqual(self.app.clipboard().text(), reply)                 # as Claude wrote it
        d.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier))
        self.app.processEvents()
        self.assertNotEqual(self.overlay._view, view.DETAIL)

    def test_no_reply_no_expand(self):
        from claudenotch_win.notchcards import IdleCardView
        self.overlay.show_reply()                                         # nothing yet: no card
        self.assertIsNone(self.overlay.detail)
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s2", "cwd": os.getcwd(),
                                 "prompt": "go"})
        _, _, _, sessions = self.state.snapshot()
        self.assertIsNone(IdleCardView(sessions).expand_button)

    def test_mode_and_files_badges_on_the_open_notch(self):
        from claudenotch_win.notchcards import IdleCardView
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": os.getcwd(),
                                 "prompt": "go", "permission_mode": "bypassPermissions"})
        for f in ("a.py", "b.py"):
            self.state.handle_event({"hook_event_name": "PostToolUse", "session_id": "s1", "cwd": os.getcwd(),
                                     "tool_name": "Edit", "tool_input": {"file_path": f}})
        _, _, _, sessions = self.state.snapshot()
        card = IdleCardView(sessions)
        self.assertEqual(card.mode_badge.toolTip(), "Permissions are bypassed, every action runs without asking")
        self.assertIsNotNone(card.files_badge)
        plain = IdleCardView([])
        self.assertIsNone(plain.mode_badge)
        self.assertGreater(card.content_width, plain.content_width)

    def test_minimize_a_question_to_the_stub_and_back(self):
        from PySide6.QtCore import QEvent, QPointF, Qt
        from PySide6.QtGui import QMouseEvent
        from claudenotch_win import view
        card = QuestionCard(protocol.parse_questions({"tool_input": {"questions": [
            {"question": "Which one?", "header": "Pick", "options": [{"label": "A"}, {"label": "B"}]}]}}),
            os.getcwd(), "s1")
        self.state.enqueue_question(card)
        self.app.processEvents()
        self.assertEqual(self.overlay._view, view.QUESTION)
        self.overlay.buttons["minimize"].mouseReleaseEvent(
            QMouseEvent(QEvent.MouseButtonRelease, QPointF(2, 2), QPointF(2, 2), Qt.LeftButton, Qt.NoButton,
                        Qt.NoModifier))
        self.app.processEvents()
        self.assertNotEqual(self.overlay._view, view.QUESTION)       # put away, not answered
        self.assertEqual(self.state.questions, [card])
        stub = self.overlay._stub_rect()
        self.assertIsNotNone(stub)
        r = self.overlay._card_rect(*self.overlay._sizer.size)
        self.assertLess(stub.left(), r.left())                       # to the notch's left
        self.assertLessEqual(stub.width() + r.width(), self.overlay._window_size()[0])
        click = QMouseEvent(QEvent.MouseButtonPress, stub.center(), stub.center(), Qt.LeftButton, Qt.LeftButton,
                            Qt.NoModifier)
        self.overlay.mousePressEvent(click)
        self.app.processEvents()
        self.assertEqual(self.overlay._view, view.QUESTION)          # back
        self.assertIsNone(self.overlay._stub_rect())

    def test_session_page_lines_and_files_and_the_advice_card(self):
        from claudenotch import statusline
        from claudenotch.settings import Store
        from claudenotch_win import settings_window
        from claudenotch_win.notchcards import NoticeCardView
        from claudenotch_win import notchwidgets as nw
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "a", "cwd": os.getcwd(),
                                 "prompt": "go"})
        self.state.note_status(statusline.parse(statusline.flatten({
            "session_id": "a", "model": {"id": "claude-opus-5-5"},
            "cost": {"total_cost_usd": 1.0, "total_lines_added": 120, "total_lines_removed": 34}})))
        self.state.handle_event({"hook_event_name": "PostToolUse", "session_id": "a", "cwd": os.getcwd(),
                                 "tool_name": "Edit", "tool_input": {"file_path": os.path.abspath(__file__)}})
        w = settings_window.SettingsWindow(self.state, Store(persist=False), None, self.overlay)
        try:
            texts = [l.text() for l in w.work_box.findChildren(settings_window.kit.QLabel)]
            self.assertIn("+120", texts)
            self.assertIn("net +86", texts)
            self.assertIn(os.path.basename(__file__), texts)
        finally:
            w.close()
            w.deleteLater()
        # A second session in the same folder: the advice, as a ClaudeNotch card that wraps.
        self.state.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "b", "cwd": os.getcwd(),
                                 "prompt": "go"})
        advice = [t for t in self.state.toasts if t.kind == "advice"]
        self.assertEqual(len(advice), 1)
        view = NoticeCardView(advice[0], 444)
        self.assertTrue(view.findChildren(nw.LinesText))

    def test_the_model_gate_card(self):
        from claudenotch_win import cardmodel
        self._with_settings(gate_model_upgrades=True)
        self.overlay.render()
        self.assertTrue(self.state.gate_model_upgrades)
        got = []
        card = PermissionCard("PreModelSwitch", {"from_model": "claude-sonnet-5-5", "to_model": "claude-opus-5-5"},
                              os.getcwd(), protocol.PERMISSION, "s1", resolve=lambda d, r: got.append(d))
        self.state.enqueue_permission(card)
        self.app.processEvents()
        self.assertNotIn("always", self.overlay.buttons)                # no rule may answer it
        self.assertEqual(cardmodel.card_text(card).title, "Switch to a pricier model?")
        self.overlay.buttons["allow"].click()
        self.app.processEvents()
        self.assertEqual(got, ["allow"])
        from claudenotch.state import Toast
        text = cardmodel.notice_text(Toast("Model switched", "sonnet 5.5 to opus 5.5", kind="model", cwd="/p"))
        self.assertEqual((text.source, text.title, text.detail), ("Claude Code", "Model switched",
                                                                  "sonnet 5.5 to opus 5.5"))

    def test_dragging_a_folder_over_the_notch_shows_the_drop_panel(self):
        import tempfile
        from unittest import mock
        from PySide6.QtCore import QMimeData, QPointF, Qt, QUrl
        from PySide6.QtGui import QDragEnterEvent, QDragLeaveEvent, QDragMoveEvent, QDropEvent
        from claudenotch_win import terminal, view
        with tempfile.TemporaryDirectory() as d, mock.patch.object(terminal, "launch") as launch:
            mime = QMimeData()
            mime.setUrls([QUrl.fromLocalFile(d)])
            far = QPointF(1, 1)
            self.overlay.dragEnterEvent(QDragEnterEvent(far.toPoint(), Qt.CopyAction, mime, Qt.LeftButton,
                                                        Qt.NoModifier))
            self.app.processEvents()
            self.assertEqual(self.overlay._view, view.DROP)
            panel = self.overlay._drop_view
            self.assertFalse(panel.hot)                                   # blue: "Drop here"
            centre = panel.mapTo(self.overlay, panel.rect().center())
            self.overlay.dragMoveEvent(QDragMoveEvent(centre, Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier))
            self.assertTrue(panel.hot)                                    # green: "Release to open"
            self.overlay.dragLeaveEvent(QDragLeaveEvent())
            self.app.processEvents()
            self.assertNotEqual(self.overlay._view, view.DROP)            # the drag left: back to normal
            self.overlay.dragEnterEvent(QDragEnterEvent(centre, Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier))
            self.overlay.dropEvent(QDropEvent(QPointF(centre), Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier))
            self.app.processEvents()
            launch.assert_called_once()
            self.assertNotEqual(self.overlay._view, view.DROP)

    def test_first_run_window_starts_with_everything_on_and_applies_it(self):
        from unittest import mock
        from claudenotch.settings import Store
        from claudenotch_win import onboarding
        store = Store(persist=False)
        with mock.patch.object(onboarding.winstatus, "install_hooks") as hooks_,                 mock.patch.object(onboarding.autostart, "set_enabled") as login:
            w = onboarding.Onboarding(self.state, store)
            self.assertEqual(w.choices(), {"start_at_login": True, "auto_approve": True,
                                           "auto_approve_scope": "everything", "auto_approve_dangerous": "allow"})
            self.assertFalse(w.switches["hooks"].isEnabled())           # required
            w.switches["auto"].setChecked(False)                         # destructive follows auto off
            self.assertFalse(w.switches["danger"].isEnabled())
            self.assertEqual(w.choices()["auto_approve_dangerous"], "ask")
            w.switches["auto"].setChecked(True)
            w.switches["danger"].setChecked(True)
            w.finish()
            self.app.processEvents()
            hooks_.assert_called_once()
            login.assert_called_once_with(True)
            v = store.value
            self.assertEqual((v.auto_approve, v.auto_approve_dangerous, v.onboarded), (True, "allow", True))
            self.assertIn("ClaudeNotch is running", [t.title for t in self.state.toasts])
        closed = onboarding.Onboarding(self.state, Store(persist=False))
        closed.close()                                                   # closed without choosing
        self.assertTrue(closed.store.value.onboarded)
        self.assertFalse(closed.store.value.auto_approve)

    def test_app_messages_go_to_the_notch_unless_toasts_are_on(self):
        from claudenotch_win.tray import Tray
        from claudenotch.settings import Store
        store = Store(persist=False)
        tray = Tray(self.overlay, store, on_settings=lambda: None, on_quit=lambda: None)
        shown = []
        tray.showMessage = lambda *a, **k: shown.append(a[0])
        tray.alert("Could not start Claude there", "No terminal.")
        self.assertEqual((shown, self.state.toasts[-1].title), ([], "Could not start Claude there"))
        store.update(desktop_notifications=True)
        tray.alert("Toast now", "x")
        self.assertEqual(shown, ["Toast now"])

if __name__ == "__main__":
    unittest.main()


@unittest.skipUnless(HAVE_QT, "needs PySide6")
class HooksSwitchSettingsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication([])

    def test_the_row_says_so_and_reinstall_fixes_it(self):
        import json
        import os
        import tempfile
        from unittest import mock
        from claudenotch import hooks
        from claudenotch.settings import Store
        from claudenotch_win import settings_window
        with tempfile.TemporaryDirectory() as d, mock.patch.dict(
                os.environ, {"CLAUDE_CONFIG_DIR": d, "HOME": d, "APPDATA": d, "USERPROFILE": d}):
            hooks.install()
            path = hooks.settings_path()
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            with open(path, "w", encoding="utf-8") as f:
                json.dump(dict(data, disableAllHooks=True), f)
            w = settings_window.SettingsWindow(AppState(persist=False), Store(persist=False), None, None)
            try:
                w.refresh()
                self.assertIn("switched off", w.hooks_row.subtitle.text())
                w.install_btn.click()
                self.app.processEvents()
                self.assertNotIn("switched off", w.hooks_row.subtitle.text())
                with open(path, encoding="utf-8") as f:
                    self.assertNotIn("disableAllHooks", json.load(f))
            finally:
                w.close()
                w.deleteLater()
                self.app.processEvents()


class StepAsideSettingsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication([])

    def test_the_notch_page_has_both_switches_and_they_save(self):
        from claudenotch.settings import Store
        from claudenotch_win import settings_window
        store = Store(persist=False)
        w = settings_window.SettingsWindow(AppState(persist=False), store, None, None)
        try:
            w.refresh()
            for key in ("step_aside", "push_to_open"):
                self.assertTrue(w.switches[key].isChecked(), key)
                w.switches[key].click()
                self.app.processEvents()
                self.assertFalse(getattr(store.value, key), key)
        finally:
            w.close()
            w.deleteLater()
            self.app.processEvents()
