"""Tests of supervise.pl, the supervisor the simulator test runner runs xcodebuild under.

Each test runs it over a stand-in command, a shell script in place of xcodebuild that prints what
the test gives it, and where the test needs one, a stand-in simulator: a script named like launchd_sim
whose command line names the device, and its child, a script named like the test host. No simulator,
Xcode or real xcodebuild is involved.
"""

import os
import pathlib
import platform
import stat
import subprocess
import tempfile
import time
import unittest

SUPERVISE = pathlib.Path("tools/apple_simulator/supervise.pl").resolve()
UDID = "0A1B2C3D-0000-4000-8000-00000000ABCD"


def write_script(path, text):
    path.write_text(text)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


def running(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    # A child that ended but wasn't reaped yet is a zombie, gone for every purpose here.
    state = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True).stdout
    return bool(state.strip()) and not state.strip().startswith("Z")


class SuperviseTest(unittest.TestCase):
    def setUp(self):
        self.work = pathlib.Path(tempfile.mkdtemp(dir=os.environ.get("TEST_TMPDIR")))

    def supervise(self, command, *, silence=300, footprint_limit=10 * 1024**3, grace=15, timeout=60):
        arguments = [
            "/usr/bin/perl", str(SUPERVISE),
            "--lock", str(self.work / "run.lock"), "--lock-wait", "5",
            "--grace", str(grace), "--silence", str(silence),
            "--footprint-limit", str(footprint_limit), "--footprint-interval", "1",
            "--udid", UDID, "--host-executable", "test_host",
            "--", str(command),
        ]
        started = time.monotonic()
        result = subprocess.run(arguments, capture_output=True, text=True, timeout=timeout)
        return result, time.monotonic() - started

    def test_a_command_that_ends_passes_its_output_and_status_through(self):
        command = write_script(self.work / "xcodebuild", "#!/bin/bash\necho 'a line'\nexit 3\n")

        actual, _ = self.supervise(command)

        self.assertEqual(actual.returncode, 3)
        self.assertEqual(actual.stdout, "a line\n")

    def test_a_command_still_running_after_the_tests_ended_is_stopped_after_the_grace_and_passes(self):
        command = write_script(self.work / "xcodebuild", "\n".join([
            "#!/bin/bash",
            "echo '\u2714 Test run with 3 tests in 1 suite passed after 0.5 seconds.'",
            "exec sleep 600",
            "",
        ]))

        actual, elapsed = self.supervise(command, grace=2)

        self.assertEqual(actual.returncode, 0)
        self.assertIn("still running 2s after the tests ended", actual.stderr)
        self.assertLess(elapsed, 30)

    def test_a_run_that_prints_nothing_for_the_silence_is_stopped_naming_the_last_test_started(self):
        command = write_script(self.work / "xcodebuild", "\n".join([
            "#!/bin/bash",
            "echo '\u25c7 Test first() started.'",
            "echo '\u2714 Test first() passed after 0.1 seconds.'",
            "echo '\u25c7 Test second() started.'",
            "exec sleep 600",
            "",
        ]))

        actual, elapsed = self.supervise(command, silence=2)

        self.assertEqual(actual.returncode, 124)
        self.assertIn("error: the test run printed nothing for 2s; stopping the run", actual.stderr)
        self.assertIn("error: the last test started: Test second() started.", actual.stderr)
        self.assertIn("error: the test host's footprint: unknown", actual.stderr)
        self.assertLess(elapsed, 30)

    @unittest.skipUnless(platform.system() == "Darwin" and os.path.exists("/usr/bin/footprint"), "footprint is macOS's")
    def test_a_test_host_past_the_footprint_limit_is_stopped_with_the_run_naming_its_footprint(self):
        # The host holds about 64 MB, over a limit of 16 MB; the command keeps printing, so only the
        # footprint can stop it.
        host = write_script(self.work / "test_host", "\n".join([
            "#!/usr/bin/perl",
            "my $held = 'x' x (64 * 1024 * 1024);",
            "open(my $ready, '>', $ARGV[0]); close($ready);",
            "sleep 600;",
            "",
        ]))
        ready = self.work / "ready"
        simulator = write_script(self.work / "launchd_sim", f'#!/bin/bash\n"{host}" "{ready}" &\necho $! >"{self.work}/host.pid"\nwait\n')
        simulator_process = subprocess.Popen([str(simulator), f"/Devices/{UDID}/data/var/run/launchd_bootstrap.plist"])
        # Cleanups run last first: kill, then reap.
        self.addCleanup(simulator_process.wait)
        self.addCleanup(simulator_process.kill)
        deadline = time.monotonic() + 20
        while not ready.exists():
            self.assertLess(time.monotonic(), deadline, "the stand-in host never started")
            time.sleep(0.05)
        host_pid = int((self.work / "host.pid").read_text())
        self.addCleanup(lambda: running(host_pid) and os.kill(host_pid, 9))
        command = write_script(self.work / "xcodebuild", "\n".join([
            "#!/bin/bash",
            "echo '\u25c7 Test heavy() started.'",
            "while true; do echo 'still going'; sleep 0.2; done",
            "",
        ]))

        actual, elapsed = self.supervise(command, footprint_limit=16 * 1024 * 1024)

        self.assertEqual(actual.returncode, 124)
        self.assertIn("error: the test host's footprint passed 16 MB; stopping the run", actual.stderr)
        self.assertIn("error: the last test started: Test heavy() started.", actual.stderr)
        self.assertRegex(actual.stderr, r"error: the test host's footprint: (6[4-9]|[7-9]\d|1\d\d) MB")
        self.assertLess(elapsed, 30)
        deadline = time.monotonic() + 5
        while running(host_pid) and time.monotonic() < deadline:
            time.sleep(0.05)
        self.assertFalse(running(host_pid))

    def test_a_host_of_another_simulator_is_not_measured(self):
        host = write_script(self.work / "test_host", "\n".join([
            "#!/usr/bin/perl",
            "my $held = 'x' x (64 * 1024 * 1024);",
            "open(my $ready, '>', $ARGV[0]); close($ready);",
            "sleep 600;",
            "",
        ]))
        ready = self.work / "ready"
        simulator = write_script(self.work / "launchd_sim", f'#!/bin/bash\n"{host}" "{ready}" &\nwait\n')
        other = subprocess.Popen([str(simulator), "/Devices/FFFFFFFF-0000-4000-8000-000000000000/data/var/run/launchd_bootstrap.plist"])
        self.addCleanup(lambda: subprocess.run(["pkill", "-f", str(host)]))
        self.addCleanup(other.wait)
        self.addCleanup(other.kill)
        deadline = time.monotonic() + 20
        while not ready.exists():
            self.assertLess(time.monotonic(), deadline, "the stand-in host never started")
            time.sleep(0.05)
        command = write_script(self.work / "xcodebuild", "#!/bin/bash\nfor i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do echo tick; sleep 0.2; done\n")

        actual, _ = self.supervise(command, footprint_limit=16 * 1024 * 1024)

        self.assertEqual(actual.returncode, 0)
        self.assertNotIn("footprint", actual.stderr)


if __name__ == "__main__":
    unittest.main()
