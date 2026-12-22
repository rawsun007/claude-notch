import unittest

from claudenotch import attachments
from claudenotch.state import AppState


class Summary(unittest.TestCase):
    def test_counts_by_kind(self):
        img, doc = {"type": "image", "file_path": "/secret/shot.png"}, {"type": "document"}
        self.assertEqual(attachments.summary({"attachments": [img]}), "1 image")
        self.assertEqual(attachments.summary({"attachments": [doc, img, doc]}), "1 image, 2 documents")

    def test_anything_else_is_ignored(self):
        for bad in (None, "image", 3, [{"type": "video"}, "image", None]):
            self.assertEqual(attachments.summary({"attachments": bad}), "", bad)
        self.assertEqual(attachments.summary({}), "")


class Session(unittest.TestCase):
    def test_kept_until_the_next_prompt(self):
        st = AppState(persist=False)

        def prompt(**extra):
            st.handle_event({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": "/srv/a",
                             "prompt": "look", **extra})
            return st.sessions["s1"].attachments
        self.assertEqual(prompt(attachments=[{"type": "image"}, {"type": "image"}]), "2 images")
        self.assertEqual(prompt(), "")


if __name__ == "__main__":
    unittest.main()
