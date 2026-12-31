#!/usr/bin/env python3
"""Offline tests for Scripts/refuse-agent-build and the commands that call it.

A fake `uname` stands in for the Mac, and nothing here can start Swift, read the
keychain, or touch a real app, even when a refusal is missing.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parent
REPO = SCRIPTS.parent
GUARD = SCRIPTS / "refuse-agent-build"
XCODE_SWIFT = SCRIPTS / "xcode-swift.sh"
MARKERS = ("SASE_AGENT", "SASE_AGENT_NAME", "SASE_MONITOR_ID", "LC_SASE_AGENT")
BYPASS = "BOB_MAC_BUILD_BYPASS"
REFUSED = 2
# xcode-swift.sh exits 69 when the developer directory is missing. Here that means the
# command got past the guard and stopped at the toolchain lookup.
NO_TOOLCHAIN = 69


class GuardTestCase(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory(prefix="mac-agent-build-guard-")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)
        self.bin = self.temp / "bin"
        self.bin.mkdir()
        self.home = self.temp / "home"
        self.home.mkdir()
        self.set_system("Darwin")
        self.env = {
            key: value
            for key, value in os.environ.items()
            if key not in (*MARKERS, BYPASS, "CODESIGN_IDENTITY", "BASH_ENV", "ENV")
        }
        self.env.update(
            PATH=f"{self.bin}{os.pathsep}{os.environ['PATH']}",
            HOME=str(self.home),
            DEVELOPER_DIR=str(self.temp / "no-developer-dir"),
        )

    def write_script(self, path: Path, body: str) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
        path.chmod(0o755)

    def set_system(self, name: str) -> None:
        self.write_script(self.bin / "uname", f"echo {name}")

    def run_script(
        self, script: Path, *args: str, cwd: Path | None = None, **env: str
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [str(script), *args],
            cwd=cwd or self.temp,
            env={**self.env, **env},
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=30,
        )

    def assert_refused(self, result: subprocess.CompletedProcess[str]) -> None:
        self.assertEqual(result.returncode, REFUSED, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn("agents do not build", result.stderr)
        self.assertIn("Scripts/macos-ci-check", result.stderr)
        self.assertIn(BYPASS, result.stderr)


class RefuseAgentBuildTests(GuardTestCase):
    def assert_silent_pass(self, **env: str) -> None:
        result = self.run_script(GUARD, **env)
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "", ""))

    def test_each_marker_is_refused_on_a_mac(self) -> None:
        for marker in MARKERS:
            with self.subTest(marker=marker):
                self.assert_refused(self.run_script(GUARD, **{marker: "1"}))

    def test_unmarked_human_and_github_shells_pass(self) -> None:
        self.assert_silent_pass()
        self.assert_silent_pass(CI="true", GITHUB_ACTIONS="true")

    def test_blank_markers_pass(self) -> None:
        self.assert_silent_pass(**{marker: "" for marker in MARKERS})
        self.assert_silent_pass(**{marker: " \t\n" for marker in MARKERS})

    def test_linux_passes(self) -> None:
        self.set_system("Linux")
        self.assert_silent_pass(**{marker: "1" for marker in MARKERS})

    def test_bypass_prints_its_reason_on_one_stderr_line(self) -> None:
        result = self.run_script(GUARD, SASE_AGENT="1", **{BYPASS: "Bryan asked\nfor it"})
        self.assertEqual((result.returncode, result.stdout), (0, ""))
        self.assertEqual(len(result.stderr.splitlines()), 1, result.stderr)
        self.assertIn("Bryan asked for it", result.stderr)

    def test_blank_bypass_is_refused(self) -> None:
        for reason in ("", " ", "\t\n"):
            with self.subTest(reason=reason):
                self.assert_refused(self.run_script(GUARD, SASE_AGENT="1", **{BYPASS: reason}))

    def test_runs_from_standard_input(self) -> None:
        """`ssh <mac> sh -s < Scripts/refuse-agent-build` is the live check."""
        result = subprocess.run(
            ["/bin/sh", "-s"],
            input=GUARD.read_text(encoding="utf-8"),
            env={**self.env, "LC_SASE_AGENT": "1"},
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assert_refused(result)


class XcodeSwiftTests(GuardTestCase):
    def test_builds_are_refused_before_the_toolchain_lookup(self) -> None:
        for marker in MARKERS:
            for command in ("build", "test", "run"):
                with self.subTest(marker=marker, command=command):
                    self.assert_refused(self.run_script(XCODE_SWIFT, command, **{marker: "1"}))

    def test_the_guard_is_found_from_any_directory(self) -> None:
        for script, cwd in (
            (XCODE_SWIFT, self.temp),
            (Path("Scripts/xcode-swift.sh"), REPO),
            (Path("./xcode-swift.sh"), SCRIPTS),
        ):
            with self.subTest(script=str(script)):
                # A shell resolves the relative path in `cwd`, as a person's would.
                result = subprocess.run(
                    ["bash", str(script), "build"],
                    cwd=cwd,
                    env={**self.env, "SASE_AGENT": "1"},
                    capture_output=True,
                    text=True,
                    timeout=30,
                )
                self.assert_refused(result)

    def test_other_commands_reach_the_toolchain_lookup(self) -> None:
        for args in (("format", "lint"), ("--version",)):
            with self.subTest(args=args):
                result = self.run_script(XCODE_SWIFT, *args, SASE_AGENT="1")
                self.assertEqual(result.returncode, NO_TOOLCHAIN, result.stderr)
                self.assertNotIn("agents do not build", result.stderr)

    def test_help_is_allowed(self) -> None:
        result = self.run_script(XCODE_SWIFT, "--help", SASE_AGENT="1")
        self.assertEqual((result.returncode, result.stderr), (0, ""))
        self.assertIn(BYPASS, result.stdout)

    def test_unmarked_and_bypassed_builds_reach_the_toolchain_lookup(self) -> None:
        unmarked = self.run_script(XCODE_SWIFT, "build")
        self.assertEqual(unmarked.returncode, NO_TOOLCHAIN, unmarked.stderr)
        bypassed = self.run_script(
            XCODE_SWIFT, "build", "--show-bin-path", SASE_AGENT="1", **{BYPASS: "Bryan asked"}
        )
        self.assertEqual((bypassed.returncode, bypassed.stdout), (NO_TOOLCHAIN, ""))
        self.assertIn("Bryan asked", bypassed.stderr)

    def test_bundle_and_typecheck_are_covered(self) -> None:
        for name in ("bundle.sh", "typecheck-tests.sh"):
            with self.subTest(script=name):
                self.assert_refused(self.run_script(SCRIPTS / name, SASE_AGENT="1"))


class InstallTests(GuardTestCase):
    """Runs a copy of install.sh whose keychain, signing, and build steps are stubs."""

    def setUp(self) -> None:
        super().setUp()
        self.calls = self.temp / "calls"
        self.scripts = self.temp / "repo" / "Scripts"
        self.scripts.mkdir(parents=True)
        shutil.copy2(GUARD, self.scripts)
        security = self.temp / "security"
        self.write_script(security, "exit 0")
        source = (SCRIPTS / "install.sh").read_text(encoding="utf-8")
        self.assertIn("/usr/bin/security", source)
        self.install = self.scripts / "install.sh"
        self.install.write_text(
            source.replace("/usr/bin/security", str(security)), encoding="utf-8"
        )
        self.install.chmod(0o755)
        self.write_script(
            self.scripts / "create-signing-identity.sh", f'echo signing >>"{self.calls}"'
        )
        # Stops the install before it could replace an app.
        self.write_script(self.scripts / "bundle.sh", f'echo bundle >>"{self.calls}"; exit 3')

    def test_an_agent_is_refused_before_any_side_effect(self) -> None:
        self.assert_refused(self.run_script(self.install, SASE_AGENT="1"))
        self.assertFalse(self.calls.exists())
        self.assertEqual(list(self.home.iterdir()), [])

    def test_a_person_and_a_bypass_reach_signing_and_the_build(self) -> None:
        for env in ({}, {"SASE_AGENT": "1", BYPASS: "Bryan asked"}):
            with self.subTest(env=env):
                self.calls.unlink(missing_ok=True)
                result = self.run_script(self.install, **env)
                self.assertEqual((result.returncode, result.stdout), (3, ""), result.stderr)
                self.assertEqual(self.calls.read_text().split(), ["signing", "bundle"])

    def test_read_only_signing_queries_are_allowed(self) -> None:
        for option in ("--check-signing", "--print-resolved-identity"):
            with self.subTest(option=option):
                result = self.run_script(self.install, option, SASE_AGENT="1")
                self.assertEqual((result.returncode, result.stdout), (0, "-\n"), result.stderr)
                self.assertNotIn("agents do not build", result.stderr)
        self.assertFalse(self.calls.exists())


class SnoozeAcceptTests(GuardTestCase):
    """Runs a copy of snooze-accept.sh whose root is inside the test's directory."""

    def setUp(self) -> None:
        super().setUp()
        self.root = self.temp / "root"
        scripts = self.temp / "repo" / "Scripts"
        scripts.mkdir(parents=True)
        shutil.copy2(GUARD, scripts)
        source = (SCRIPTS / "snooze-accept.sh").read_text(encoding="utf-8")
        real_root = 'ROOT="/tmp/bob-wake-accept"\n'
        self.assertEqual(source.count(real_root), 1)
        self.script = scripts / "snooze-accept.sh"
        self.script.write_text(
            source.replace(real_root, f'ROOT="{self.root}"\n'), encoding="utf-8"
        )
        self.script.chmod(0o755)

    def test_up_is_refused_before_it_creates_directories(self) -> None:
        self.assert_refused(self.run_script(self.script, "up", SASE_AGENT="1"))
        self.assertFalse(self.root.exists())
        self.assertEqual(list(self.home.iterdir()), [])

    def test_rebuild_and_variant_are_refused_before_they_stop_the_app(self) -> None:
        self.root.mkdir()
        variant = self.root / "variant"
        variant.write_text("accept\n")
        # Stands in for the scratch app that `stop` would kill by its recorded PID.
        app = subprocess.Popen(["sleep", "60"])
        self.addCleanup(app.wait)
        self.addCleanup(app.kill)
        (self.root / "scratch.pid").write_text(str(app.pid))
        for args in (("rebuild", "--sha", "0" * 40), ("variant", "noauth")):
            with self.subTest(args=args):
                self.assert_refused(self.run_script(self.script, *args, SASE_AGENT="1"))
                self.assertIsNone(app.poll(), "the scratch app was stopped")
                self.assertEqual(variant.read_text(), "accept\n")

    def test_up_help_is_allowed(self) -> None:
        result = self.run_script(self.script, "up", "--help", SASE_AGENT="1")
        self.assertEqual((result.returncode, result.stderr), (0, ""))


class WiringTests(unittest.TestCase):
    """CI has no `just`, so these read the files."""

    def setUp(self) -> None:
        self.justfile = (REPO / "justfile").read_text(encoding="utf-8")
        self.workflow = (REPO / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")

    def recipe(self, name: str) -> list[str]:
        match = re.search(rf"^{name}:.*\n((?:[ \t]+.*\n)+)", self.justfile, re.MULTILINE)
        self.assertIsNotNone(match, f"no {name} recipe")
        return [line.strip() for line in match[1].splitlines()]

    def step(self, name: str) -> str:
        parts = re.split(r"^      - name: (.*)\n", self.workflow, flags=re.MULTILINE)
        steps = dict(zip(parts[1::2], parts[2::2]))
        self.assertIn(name, steps)
        return steps[name]

    def test_portable_check_starts_with_the_guard(self) -> None:
        self.assertEqual(self.recipe("portable-check")[0], "./Scripts/refuse-agent-build")
        self.assertTrue(os.access(GUARD, os.X_OK))

    def test_both_test_entry_points_run_this_file(self) -> None:
        command = f"python3 -B Scripts/{Path(__file__).name}"
        self.assertIn(command, self.recipe("check-scripts"))
        lines = [line.strip() for line in self.step("Check scripts").splitlines()]
        self.assertIn(command, lines)

    def test_bundle_needs_the_build_and_the_lint(self) -> None:
        conditions = re.findall(r"^        if: (.*)$", self.step("Bundle"), re.MULTILINE)
        self.assertEqual(
            conditions,
            [
                "${{ !cancelled() && steps.build.outcome == 'success'"
                " && steps.lint.outcome == 'success' }}"
            ],
        )
        for name, step_id in (("Build", "build"), ("Lint Swift formatting", "lint")):
            self.assertIn(f"        id: {step_id}\n", self.step(name))


if __name__ == "__main__":
    unittest.main()
