import unittest

from claudenotch import protocol
from claudenotch.state import AppState


class SessionFactsParseTests(unittest.TestCase):
    def test_reads_model_and_window(self):
        self.assertEqual(protocol.session_facts(
            {"model": "claude-opus-4-7", "context_window": {"context_window_size": 1_000_000}}),
            ("claude-opus-4-7", 1_000_000))

    def test_older_payload_has_neither(self):
        self.assertEqual(protocol.session_facts({"tool_name": "Bash"}), (None, None))

    def test_unbelievable_windows_are_dropped(self):
        for bad in (0, -5, 99_000_000_000, "200000", True, 1.5):
            self.assertIsNone(protocol.session_facts({"context_window": {"context_window_size": bad}})[1], bad)
        self.assertIsNone(protocol.session_facts({"context_window": 200_000})[1])
        self.assertEqual(protocol.session_facts({"context_window": {"context_window_size": 200_000.0}})[1], 200_000)

    def test_model_is_cleaned_trimmed_then_capped(self):
        m, _ = protocol.session_facts({"model": " claude\x07-x " + "y" * 500})
        self.assertEqual(len(m), 128)
        self.assertNotIn("\x07", m)
        self.assertIsNone(protocol.session_facts({"model": "   "})[0])


class SessionFactsStateTests(unittest.TestCase):
    def test_fills_a_gap_and_takes_the_window(self):
        st = AppState()
        st.handle_event({"hook_event_name": "SessionStart", "session_id": "s", "cwd": "/p"})
        st.note_session_facts({"session_id": "s", "model": "claude-opus-4-7",
                               "context_window": {"context_window_size": 1_000_000}})
        s = st.sessions["s"]
        self.assertEqual((s.model, s.context_window), ("claude-opus-4-7", 1_000_000))
        st.note_session_facts({"session_id": "s", "model": "Opus 4.7"})
        self.assertEqual(st.sessions["s"].model, "claude-opus-4-7")

    def test_never_creates_a_session(self):
        st = AppState()
        st.note_session_facts({"session_id": "ghost", "model": "m"})
        self.assertNotIn("ghost", st.sessions)


if __name__ == "__main__":
    unittest.main()
