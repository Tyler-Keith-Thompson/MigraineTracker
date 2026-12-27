"""Tests of tools/load-gate: which commands it holds, when it lets them through, and the hook's I/O."""

import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

RUNFILES = os.getcwd()
GATE = os.path.join(RUNFILES, "tools", "load-gate")

loader = importlib.machinery.SourceFileLoader("load_gate", GATE)
specification = importlib.util.spec_from_loader("load_gate", loader)
load_gate = importlib.util.module_from_spec(specification)
loader.exec_module(load_gate)


class FakeMachine:
    """A clock that sleeping advances, and a load average read from a list as time passes."""

    def __init__(self, loads, now=1_000_000.0):
        self.now = now
        self.loads = list(loads)

    def clock(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds

    def load(self):
        return self.loads.pop(0) if len(self.loads) > 1 else self.loads[0]


class HeavyTests(unittest.TestCase):
    def test_builds_and_tests_are_heavy(self):
        commands = [
            "bazel test //...",
            "bazel build //Sources/Greetings",
            "bazel --output_base=/tmp/x test --config=release //...",
            "perl -e 'alarm 1800; exec @ARGV' bazel test //Tests/GreetingsTests",
            "cd Benchmarks && swift build -c release",
            "swift test --parallel",
            "xcodebuild -scheme App test",
            "docker build -t app .",
            "just test",
            "just test-one //Tests/GreetingsTests",
            "just mutate Greetings --all",
            "git status && just spm-test",
            "kanban checks PT-1 -- just test",
            "env X=1 bazel test //...",
            "X=1 just test",
            "timeout 60 just test",
            "perl -e 'alarm 1800; exec @ARGV' bazel test //...",
            'bazel --output_base="/tmp/a b" test //...',
        ]
        for command in commands:
            with self.subTest(command=command):
                self.assertTrue(load_gate.is_heavy(command))

    def test_a_script_handed_to_a_shell_is_heavy_when_it_builds(self):
        commands = [
            "bash -c 'cd x && just test'",
            'sh -c "just test"',
            "/bin/bash -o pipefail -c 'just test | tail'",
            "eval 'cd x; just test'",
            "bash <<'E'\ncd x\njust test\nE",
            "cat <<E | bash\njust test\nE",
            'echo "$(just test)"',
            'echo "`just test`"',
        ]
        for command in commands:
            with self.subTest(command=command):
                self.assertTrue(load_gate.is_heavy(command))

    def test_text_that_only_mentions_a_build_is_light(self):
        commands = [
            "git commit -F - <<'E'\n[main] - Don't rerun it\n\nChecked: just test, bazel test //...\nE",
            "git commit -m \"$(cat <<'EOF'\nIt's fixed; run just test\nEOF\n)\"",
            "cat > run.sh <<-E\n\tjust test\n\tE",
            'git commit -m "Run just test first"',
            'git commit -m "It just works"',
            'git commit -m "Say \\"now just test\\" twice"',
            "grep -rnE 'swift test|just mutate' .",
            "git status  # then just test",
        ]
        for command in commands:
            with self.subTest(command=command):
                self.assertFalse(load_gate.is_heavy(command))

    def test_a_build_after_text_that_mentions_one_is_heavy(self):
        commands = [
            'git commit -m "It just works" && just test',
            "git commit -F - <<'E' && just test\nIt works\nE",
            "git commit -F - <<'E'\nIt works\nE\njust test",
            "# don't wait\njust test-one 'X'",
            "echo it\\'s && just test-one 'X'",
            "echo 'unclosed && just test",
        ]
        for command in commands:
            with self.subTest(command=command):
                self.assertTrue(load_gate.is_heavy(command))

    def test_other_commands_are_light(self):
        commands = [
            "git status",
            "bazel query 'rdeps(//Tests/..., //Sources/X)'",
            "bazel shutdown",
            "bazel info output_base",
            "just modules",
            "just resolve",
            "just --list",
            "ls bazel-testlogs",
            "grep -n 'swift build' README.md",
            "python3 scripts/modules.py",
        ]
        for command in commands:
            with self.subTest(command=command):
                self.assertFalse(load_gate.is_heavy(command))


class GateTests(unittest.TestCase):
    def setUp(self):
        self.state = tempfile.mkdtemp(dir=os.environ.get("TEST_TMPDIR"))

    def tearDown(self):
        shutil.rmtree(self.state, ignore_errors=True)

    def gate(self, machine, max_load=1.0, spacing=20, max_wait=600):
        return load_gate.Gate(self.state, max_load, spacing, max_wait,
                              clock=machine.clock, load=machine.load, sleep=machine.sleep)

    def test_an_idle_machine_lets_a_command_through_at_once(self):
        machine = FakeMachine([0.2])

        actual = self.gate(machine).wait()

        self.assertEqual(actual, 0)

    def test_a_busy_machine_holds_the_command_until_the_load_falls(self):
        machine = FakeMachine([2.0, 1.5, 1.2, 0.9])
        expected = 3 * load_gate.POLL_SECONDS

        actual = self.gate(machine).wait()

        self.assertEqual(actual, expected)

    def test_a_load_at_the_limit_passes(self):
        machine = FakeMachine([1.0])

        actual = self.gate(machine).wait()

        self.assertEqual(actual, 0)

    def test_a_second_command_waits_out_the_spacing_after_the_first(self):
        machine = FakeMachine([0.1])
        self.gate(machine).wait()
        expected = 20

        actual = self.gate(machine).wait()

        self.assertEqual(actual, expected)

    def test_a_command_after_the_spacing_starts_at_once(self):
        machine = FakeMachine([0.1])
        self.gate(machine).wait()
        machine.now += 21

        actual = self.gate(machine).wait()

        self.assertEqual(actual, 0)

    def test_a_machine_that_stays_busy_lets_the_command_through_after_the_maximum_wait(self):
        machine = FakeMachine([8.0])
        expected = 60

        actual = self.gate(machine, max_wait=60).wait()

        self.assertEqual(actual, expected)

    def test_an_unreadable_stamp_counts_as_no_earlier_admission(self):
        with open(os.path.join(self.state, "last-admission"), "w") as file:
            file.write("not a time\n")
        machine = FakeMachine([0.1])

        actual = self.gate(machine).wait()

        self.assertEqual(actual, 0)


class MaxWaitTests(unittest.TestCase):
    # Hook inputs as Claude Code sends them, trimmed: a subagent's alone carries agent_id and
    # agent_type.
    MAIN_THREAD = {"session_id": "s", "hook_event_name": "PreToolUse", "tool_name": "Bash",
                   "tool_input": {"command": "just test"}}
    SUBAGENT = {**MAIN_THREAD, "agent_id": "a5342817fed530950", "agent_type": "general-purpose"}

    def max_wait(self, payload, **environment):
        saved = {name: value for name, value in os.environ.items() if name.startswith("LOAD_GATE")}
        for name in saved:
            del os.environ[name]
        os.environ.update(environment)
        try:
            return load_gate.max_wait(payload)
        finally:
            for name in environment:
                del os.environ[name]
            os.environ.update(saved)

    def test_a_main_threads_command_waits_up_to_ten_minutes(self):
        expected = 600

        actual = self.max_wait(self.MAIN_THREAD)

        self.assertEqual(actual, expected)

    def test_a_subagents_command_waits_up_to_one_minute(self):
        expected = 60

        actual = self.max_wait(self.SUBAGENT)

        self.assertEqual(actual, expected)

    def test_each_limit_takes_its_own_setting(self):
        expected = (900, 120)

        actual = (self.max_wait(self.MAIN_THREAD, LOAD_GATE_MAX_WAIT="900", LOAD_GATE_SUBAGENT_MAX_WAIT="120"),
                  self.max_wait(self.SUBAGENT, LOAD_GATE_MAX_WAIT="900", LOAD_GATE_SUBAGENT_MAX_WAIT="120"))

        self.assertEqual(actual, expected)

    def test_a_subagent_never_waits_longer_than_the_overall_limit(self):
        expected = 30

        actual = self.max_wait(self.SUBAGENT, LOAD_GATE_MAX_WAIT="30")

        self.assertEqual(actual, expected)

    def test_input_without_agent_fields_is_a_main_threads(self):
        expected = 600

        actual = self.max_wait({"tool_input": {"command": "just test"}, "agent_id": ""})

        self.assertEqual(actual, expected)


class HookTests(unittest.TestCase):
    def setUp(self):
        self.state = tempfile.mkdtemp(dir=os.environ.get("TEST_TMPDIR"))

    def tearDown(self):
        shutil.rmtree(self.state, ignore_errors=True)

    def run_gate(self, stdin, **environment):
        # The caller's own LOAD_GATE settings (LOAD_GATE=off, say) would change what the gate
        # does, so each test starts from none and sets only its own.
        inherited = {name: value for name, value in os.environ.items()
                     if not name.startswith("LOAD_GATE")}
        env = dict(inherited, LOAD_GATE_STATE=self.state, **environment)
        return subprocess.run([sys.executable, "-I", GATE], input=stdin, capture_output=True,
                              text=True, env=env, timeout=60)

    def test_a_heavy_command_on_an_idle_machine_passes_silently(self):
        hook = json.dumps({"tool_name": "Bash", "tool_input": {"command": "bazel test //..."}})

        actual = self.run_gate(hook, LOAD_GATE_MAX_LOAD="1000000")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))
        self.assertTrue(os.path.exists(os.path.join(self.state, "last-admission")))

    def test_a_held_command_reports_the_wait(self):
        hook = json.dumps({"tool_name": "Bash", "tool_input": {"command": "just test"}})

        actual = self.run_gate(hook, LOAD_GATE_MAX_LOAD="-1", LOAD_GATE_MAX_WAIT="1")

        self.assertEqual(actual.returncode, 0)
        output = json.loads(actual.stdout)["hookSpecificOutput"]
        self.assertEqual(output["hookEventName"], "PreToolUse")
        self.assertIn("held this command", output["additionalContext"])

    def test_a_subagents_command_is_let_through_at_its_own_limit(self):
        hook = json.dumps({"tool_name": "Bash", "tool_input": {"command": "just test"},
                           "agent_id": "a5342817fed530950", "agent_type": "general-purpose"})

        actual = self.run_gate(hook, LOAD_GATE_MAX_LOAD="-1", LOAD_GATE_SUBAGENT_MAX_WAIT="1")

        self.assertEqual(actual.returncode, 0)
        self.assertIn("held this command", json.loads(actual.stdout)["hookSpecificOutput"]["additionalContext"])

    def run_background(self, command, cwd=RUNFILES, tool_input=None, **environment):
        hook = json.dumps({"tool_name": "Bash", "cwd": cwd,
                           "tool_input": {"command": command, "run_in_background": True, **(tool_input or {})}})
        return self.run_gate(hook, **{"CLAUDE_CODE_SESSION_ATTENDED": "1", "LOAD_GATE_MAX_LOAD": "-1", **environment})

    def test_a_background_command_on_a_busy_machine_returns_at_once_and_waits_in_its_own_job(self):
        expected = {"command": "tools/load-gate --wait 600\njust test", "run_in_background": True,
                    "description": "Run the tests", "timeout": 5000}

        # The gate's 600 s wait outlasts run_gate's own timeout, so a hook that held would fail here.
        actual = self.run_background("just test", tool_input={"description": "Run the tests", "timeout": 5000})

        self.assertEqual(actual.returncode, 0)
        output = json.loads(actual.stdout)["hookSpecificOutput"]
        self.assertEqual(output["updatedInput"], expected)
        self.assertNotIn("permissionDecision", output)
        self.assertIn("in the background", output["additionalContext"])
        self.assertFalse(os.path.exists(os.path.join(self.state, "last-admission")))

    def test_a_subagents_background_command_waits_at_most_its_own_limit(self):
        hook = json.dumps({"tool_name": "Bash", "cwd": RUNFILES, "agent_id": "a5342817fed530950",
                           "tool_input": {"command": "just test", "run_in_background": True}})

        actual = self.run_gate(hook, CLAUDE_CODE_SESSION_ATTENDED="1", LOAD_GATE_MAX_LOAD="-1")

        self.assertEqual(json.loads(actual.stdout)["hookSpecificOutput"]["updatedInput"]["command"],
                         "tools/load-gate --wait 60\njust test")

    def test_a_background_command_on_an_idle_machine_is_left_as_it_is(self):
        actual = self.run_background("just test", LOAD_GATE_MAX_LOAD="1000000")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))
        self.assertTrue(os.path.exists(os.path.join(self.state, "last-admission")))

    def test_a_background_command_that_already_waits_itself_is_left_as_it_is(self):
        actual = self.run_background("tools/load-gate --wait 600\njust test")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))

    def test_a_light_background_command_is_left_as_it_is(self):
        actual = self.run_background("git status")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))

    def test_turned_off_it_leaves_a_background_command_as_it_is(self):
        actual = self.run_background("just test", LOAD_GATE="off")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))

    def test_an_unattended_sessions_background_command_waits_in_the_hook(self):
        for attended in ["0", ""]:
            actual = self.run_background("just test", CLAUDE_CODE_SESSION_ATTENDED=attended, LOAD_GATE_MAX_WAIT="1")

            output = json.loads(actual.stdout)["hookSpecificOutput"]
            self.assertNotIn("updatedInput", output)
            self.assertIn("held this command", output["additionalContext"])

    def test_a_background_command_where_this_gate_isnt_at_its_path_waits_in_the_hook(self):
        older = os.path.join(self.state, "older")
        os.makedirs(os.path.join(older, "tools"))
        with open(os.path.join(older, "tools", "load-gate"), "w") as file:
            file.write("#!/bin/sh\n")
        for cwd in [self.state, older]:
            actual = self.run_background("just test", cwd=cwd, LOAD_GATE_MAX_WAIT="1")

            output = json.loads(actual.stdout)["hookSpecificOutput"]
            self.assertNotIn("updatedInput", output)
            self.assertIn("held this command", output["additionalContext"])

    def test_a_changed_command_waits_then_runs_the_original_as_it_was_written(self):
        command = "cat <<'E' # bazel test\n$HOME \"it's\"\nE\nprintf '%s\\n' \"a  b\" 'c\"d'\nbazel test //... 2>/dev/null; exit 7"
        original = subprocess.run(["bash", "-c", command], capture_output=True, text=True, env={"PATH": "/nowhere:/bin"})
        changed = json.loads(self.run_background(command, LOAD_GATE_MAX_WAIT="1").stdout)
        environment = dict(os.environ, LOAD_GATE_STATE=self.state, LOAD_GATE_MAX_LOAD="-1", PATH="/usr/bin:/bin")
        environment.pop("LOAD_GATE", None)

        actual = subprocess.run(["bash", "-c", changed["hookSpecificOutput"]["updatedInput"]["command"]],
                                cwd=RUNFILES, capture_output=True, text=True, env=environment, timeout=60)

        self.assertEqual((actual.returncode, actual.stdout, actual.stderr),
                         (7, original.stdout, original.stderr))
        self.assertTrue(os.path.exists(os.path.join(self.state, "last-admission")))

    def test_a_light_command_is_never_held(self):
        hook = json.dumps({"tool_name": "Bash", "tool_input": {"command": "git status"}})

        actual = self.run_gate(hook, LOAD_GATE_MAX_LOAD="-1")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))
        self.assertFalse(os.path.exists(os.path.join(self.state, "last-admission")))

    def test_turned_off_it_holds_nothing(self):
        hook = json.dumps({"tool_name": "Bash", "tool_input": {"command": "bazel test //..."}})

        actual = self.run_gate(hook, LOAD_GATE="off", LOAD_GATE_MAX_LOAD="-1")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))

    def test_input_that_isnt_a_hook_payload_passes(self):
        actual = self.run_gate("not json")

        self.assertEqual((actual.returncode, actual.stdout), (0, ""))


if __name__ == "__main__":
    unittest.main()
