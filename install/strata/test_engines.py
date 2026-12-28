from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch
from install_switch import install

env = runpy.run_path(str(Path(__file__).with_name("local-model")))["state"].__globals__


class EngineTests(unittest.TestCase):
    def test_install(self):
        with tempfile.TemporaryDirectory() as root:
            home = Path(root)
            helper = home / ".local/bin/local-model"
            install(home)
            helper.chmod(0o600)
            install(home)
            self.assertEqual(helper.stat().st_mode & 0o777, 0o700)
            helper.write_text("custom")
            with self.assertRaises(SystemExit):
                install(home)
            self.assertEqual(helper.read_text(), "custom")

    def test_rollback(self):
        with tempfile.TemporaryDirectory() as root:
            home = Path(root)
            (home / ".config").touch()
            with self.assertRaises(OSError):
                install(home)
            self.assertFalse((home / ".local/bin/local-model").exists())

    def test_multiple(self):
        models = [{"acquisitionState": {"residencyState": {"_tag": "Ready"}}}] * 2
        with patch.dict(env, magnitude=lambda _: {"models": models, "initializing": False}):
            with self.assertRaisesRegex(RuntimeError, "Multiple"):
                env["resident"]("qwen")

    def test_lock(self):
        with tempfile.TemporaryDirectory() as root, patch.dict(env, runtime=Path(root)):
            with env["locked"]():
                with self.assertRaises(BlockingIOError):
                    with env["locked"]():
                        self.fail()
            path = Path(root) / "local-model-switch.lock"
            path.unlink()
            path.symlink_to(Path(root) / "other")
            with self.assertRaises(OSError):
                with env["locked"]():
                    self.fail()
            self.assertFalse(path.resolve().exists())

    def test_busy(self):
        with patch("subprocess.check_output", return_value=b"1 0 connected"):
            with self.assertRaisesRegex(RuntimeError, "busy"):
                env["idle"](11434)

    def test_wrong_context(self):
        with patch.dict(env, ollama=lambda *a: {"models": [{"name": "mimo-v2.6:agent128k", "context_length": 32768}]}):
            with self.assertRaisesRegex(RuntimeError, "context"):
                env["loaded"]("mimo-v2.6:agent128k")

    def test_no_reload(self):
        model = "mimo-v2.6:agent128k"
        with patch.dict(env, state=lambda _: "inactive", ollama=lambda *a: {
                "models": [{"name": model, "context_length": 131072}]}):
            env["prepare"](model)

    def test_unknown(self):
        with self.assertRaises(ValueError):
            env["prepare"]("--help")

    def test_missing_before_unload(self):
        with patch.dict(env, ollama=lambda path: {"models": []}):
            with self.assertRaisesRegex(RuntimeError, "Missing"):
                env["prepare"]("mimo-v2.6:agent128k")

    def test_timeout(self):
        with self.assertRaisesRegex(RuntimeError, "low memory"):
            env["wait_for"](lambda: False, 0, "low memory")

    def test_busy_strata(self):
        with patch.dict(env, state=lambda name: "active" if name == "strata-nano" else "inactive",
                        status=lambda: {"activity": {"in_flight": 1}}), patch("subprocess.run") as run:
            with self.assertRaisesRegex(SystemExit, "busy"):
                env["switch"]("magnitude")
            run.assert_not_called()
