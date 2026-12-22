import json
import os
import tempfile
import unittest

from claudenotch import sandboxhost as sh


def sb(enabled=True, domains=None, env=None):
    f = {"sandbox": {"enabled": enabled, "network": {"allowedDomains": domains or []}}}
    if env:
        f["env"] = env
    return f


class Blocked(unittest.TestCase):
    def test_sandbox_and_proxy_without_our_host(self):
        self.assertTrue(sh.blocked([sb(env={"HTTPS_PROXY": "http://p:1"})], environ={}))

    def test_listed_or_wildcard_is_fine(self):
        self.assertFalse(sh.blocked([sb(domains=["127.0.0.1"], env={"HTTPS_PROXY": "x"})], environ={}))
        self.assertFalse(sh.blocked([sb(domains=["*"], env={"HTTPS_PROXY": "x"})], environ={}))

    def test_quiet_without_proxy_or_sandbox(self):
        self.assertFalse(sh.blocked([sb()], environ={}))
        self.assertFalse(sh.blocked([sb(enabled=False, env={"http_proxy": "x"})], environ={}))
        self.assertFalse(sh.blocked([], environ={"HTTPS_PROXY": "x"}))

    def test_proxy_from_the_environment(self):
        self.assertTrue(sh.blocked([sb()], environ={"https_proxy": "http://p:1"}))
        self.assertFalse(sh.blocked([sb()], environ={"HTTPS_PROXY": ""}))


class Fix(unittest.TestCase):
    @unittest.skipIf(os.name == "nt", "POSIX file modes")
    def test_a_private_settings_file_stays_private(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "settings.json")
            with open(path, "w") as f:
                f.write("{}")
            os.chmod(path, 0o600)
            sh.apply(d)
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)

    def test_adds_host_keeps_other_keys_and_is_idempotent(self):
        src = {"theme": "dark", "sandbox": {"enabled": True, "network": {"allowedDomains": ["a.com"], "strictAllowlist": True}}}
        out = sh.allowing_hook(src)
        self.assertEqual(out["sandbox"]["network"]["allowedDomains"], ["a.com", "127.0.0.1"])
        self.assertEqual(out["theme"], "dark")
        self.assertTrue(out["sandbox"]["network"]["strictAllowlist"])
        self.assertEqual(sh.allowing_hook(out), out)
        self.assertEqual(src["sandbox"]["network"]["allowedDomains"], ["a.com"])

    def test_apply_writes_and_refuses_bad_json(self):
        with tempfile.TemporaryDirectory() as d:
            sh.apply(d)
            with open(os.path.join(d, "settings.json")) as f:
                self.assertEqual(json.load(f)["sandbox"]["network"]["allowedDomains"], ["127.0.0.1"])
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, "settings.json"), "w") as f:
                f.write("nope")
            with self.assertRaises(ValueError):
                sh.apply(d)
            with open(os.path.join(d, "settings.json")) as f:
                self.assertEqual(f.read(), "nope")


if __name__ == "__main__":
    unittest.main()
