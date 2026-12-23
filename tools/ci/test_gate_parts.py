import pathlib
import subprocess
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from build_slot import HELD_BY_AN_OUTER_COMMAND, hold_build_slot
from passed_commands import KEPT, PassedCommands

BUILD_SLOT = pathlib.Path(__file__).resolve().parent / "build_slot.py"


class InTemporaryDirectory(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = pathlib.Path(temporary.name)


class BuildSlots(InTemporaryDirectory):
    def test_a_build_past_the_last_slot_waits_until_one_is_free(self):
        first, second = (hold_build_slot(self.directory, 2, "") for _ in range(2))
        self.addCleanup(second.close)
        third_started = threading.Event()

        def hold_third():
            with hold_build_slot(self.directory, 2, "waiting, as the test expects"):
                third_started.set()

        third = threading.Thread(target=hold_third, daemon=True)
        third.start()
        self.assertFalse(third_started.wait(0.5))
        first.close()
        self.assertTrue(third_started.wait(10))
        third.join(10)

    def test_a_command_passes_on_its_exit_code_and_marks_the_slot_held(self):
        script = f"import os, sys; sys.exit(7 if '{HELD_BY_AN_OUTER_COMMAND}' in os.environ else 1)"
        run = subprocess.run([sys.executable, str(BUILD_SLOT), sys.executable, "-c", script], cwd=BUILD_SLOT.parent, timeout=60)
        self.assertEqual(run.returncode, 7)


class CommandsThatPassed(InTemporaryDirectory):
    def test_only_the_same_command_on_the_same_files_and_compiler_is_known(self):
        path = self.directory / "passed"
        PassedCommands(path, "tree", "0.16.0").add(["zig", "build", "check"])
        self.assertTrue(PassedCommands(path, "tree", "0.16.0").includes(["zig", "build", "check"]))
        self.assertFalse(PassedCommands(path, "tree", "0.16.0").includes(["zig", "build", "test"]))
        self.assertFalse(PassedCommands(path, "other", "0.16.0").includes(["zig", "build", "check"]))
        self.assertFalse(PassedCommands(path, "tree", "0.17.1").includes(["zig", "build", "check"]))

    def test_the_oldest_are_forgotten(self):
        passed = PassedCommands(self.directory / "passed", "tree", "0.16.0")
        for number in range(KEPT + 1):
            passed.add([str(number)])
        self.assertFalse(passed.includes(["0"]))
        self.assertTrue(passed.includes([str(KEPT)]))


if __name__ == "__main__":
    unittest.main()
