"""Offline regression checks: no services or GPU required."""
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch, call

switch = runpy.run_path(str(Path(__file__).with_name("local-model")))["switch"]
env = switch.__globals__


class SwitchTests(unittest.TestCase):
    def test_memory(self):
        with patch.object(Path, "read_text", return_value="MemAvailable: 53477376 kB"), \
             patch("subprocess.check_output", side_effect=[b"10000", b"9874", b"9873"]):
            env["check_memory"]()
            env["check_memory"]()
            with self.assertRaisesRegex(RuntimeError, "RAM 52224 MiB.*VRAM 9873 MiB.*short 1 MiB"):
                env["check_memory"]()

    def test_restore(self):
        states = iter(["inactive", "active", "active", "inactive", "inactive"])
        with patch.dict(env, state=lambda name: next(states)), \
             patch("subprocess.check_output", side_effect=[b"", "Active model    None", "", b"10000", b"8000"]), \
             patch.object(Path, "read_text", return_value="MemAvailable: 53477376 kB"), \
             patch("subprocess.run") as run, patch.object(env["local"], "open") as url, \
             patch("json.load", return_value={"data": [{"id": env["mag"]["qwen"][0]}]}):
            with self.assertRaisesRegex(SystemExit, "Restored magnitude"):
                switch("strata-nano")
            url.assert_called_once()
            self.assertEqual(run.call_args_list, [
                call(env["ctl"] + ["stop", "magnitude"], timeout=340, check=True),
                call(env["ctl"] + ["stop", "strata-nano"], timeout=340, check=True),
                call(env["ctl"] + ["start", "magnitude"], timeout=130, check=True)])


if __name__ == "__main__":
    unittest.main()
