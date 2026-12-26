import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest import mock

spec = importlib.util.spec_from_file_location("build_release", Path(__file__).parents[1] / "build.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class BuildStartupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)

    def test_export_checks_are_read_only_and_use_the_selected_config(self):
        with mock.patch.object(module, "run_command") as execute:
            module.validate_exports("scratch.cfg", "godot")
        checks = [call.args[0] for call in execute.call_args_list]
        self.assertEqual(len(checks), 2)
        self.assertIn("--godot", checks[0])
        for command in checks:
            self.assertIn("scratch.cfg", command)
            self.assertNotIn("--fix", command)
            self.assertNotIn("--apply", command)

    def test_failed_validation_blocks_export_and_staging(self):
        with mock.patch.object(module.sys, "argv", ["build.py", "--output-dir", self.temp.name]), \
                mock.patch.object(module, "run_command", side_effect=RuntimeError("stale")) as execute:
            with self.assertRaisesRegex(RuntimeError, "Export Manager"):
                module.main()
        self.assertEqual(execute.call_count, 1)
        self.assertFalse(list(Path(self.temp.name).iterdir()))

    def test_dry_run_checks_do_not_need_an_editor(self):
        with mock.patch.object(module, "run_command") as execute:
            module.validate_exports("export_presets.cfg", None)
        self.assertNotIn("--godot", execute.call_args_list[0].args[0])

    def verify(self, output, code=0):
        result = subprocess.CompletedProcess([], code, output, "")
        with mock.patch.object(module.subprocess, "run", return_value=result) as run:
            module.verify_player_startup("fixture_game.exe", self.temp.name, "windows")
            self.assertEqual(run.call_args.args[0][-2:], ["--", "--verify-player-startup"])

    def test_successful_native_bootstrap_is_accepted(self):
        self.verify("PLAYER_STARTUP_RESULT scripts=63 failures=0\n")
        self.assertTrue((Path(self.temp.name) / "validation/windows_player_startup.log").is_file())

    def test_missing_marker_is_fatal(self):
        with self.assertRaises(RuntimeError):
            self.verify("Game started without verification")

    def test_reported_failure_is_fatal_even_with_zero_exit(self):
        with self.assertRaises(RuntimeError):
            self.verify("PLAYER_STARTUP_RESULT scripts=63 failures=1\n")

    def test_script_error_is_fatal_even_with_success_marker(self):
        with self.assertRaises(RuntimeError):
            self.verify("SCRIPT ERROR: missing fixture\nPLAYER_STARTUP_RESULT scripts=63 failures=0\n")

    def test_process_failure_is_fatal(self):
        with self.assertRaises(RuntimeError):
            self.verify("PLAYER_STARTUP_RESULT scripts=63 failures=0\n", 1)


if __name__ == "__main__":
    unittest.main()
