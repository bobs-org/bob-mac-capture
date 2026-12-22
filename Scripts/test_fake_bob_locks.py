#!/usr/bin/env python3
"""Offline tests for the locks in Tests/Fixtures/fake-bob.

A fake-bob call can outlive the test that started it, after that test deleted its
scratch folder. Every lock wait must therefore end by itself. Each call here has a
hard timeout, so an unbounded wait fails the test instead of hanging it.
"""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest


REPO = Path(__file__).resolve().parent.parent
FAKE_BOB = REPO / "Tests" / "Fixtures" / "fake-bob"
# Well under fake-bob's 30-second default, so only the missing-folder check can pass
# the tests that do not set FAKE_BOB_LOCK_TIMEOUT_SECONDS.
HARD_TIMEOUT = 10
LOCK_REFUSED = 75
RECORD_KEYS = ("argv", "HOME", "PATH", "BOB_DIR", "BOB_PRIORITY_ROLL_SEED")
FIRST_FIXTURE = "record-capture-restaurant.json"
NEXT_FIXTURE = "record-capture-blaze-bare.json"


def dead_pid() -> int:
    process = subprocess.Popen(["true"])
    process.wait()
    return process.pid


class FakeBobLockTests(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory(prefix="mac-fake-bob-locks-")
        self.addCleanup(temp.cleanup)
        self.scratch = Path(temp.name) / "scratch"
        self.scratch.mkdir()
        self.record = self.scratch / "record"
        self.record_lock = self.scratch / "record.lock"
        self.sequence = self.scratch / "record.dry-run-count"
        self.sequence_lock = self.scratch / "record.dry-run-count.lock"

    def start(self, *args: str, **env: str) -> subprocess.Popen[str]:
        process = subprocess.Popen(
            ["bash", str(FAKE_BOB), *args],
            env={
                "PATH": os.environ["PATH"],
                "HOME": str(self.scratch),
                "BOB_DIR": str(self.scratch),
                "FAKE_BOB_RECORD_PATH": str(self.record),
                **env,
            },
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        self.addCleanup(self.stop, process)
        return process

    @staticmethod
    def stop(process: subprocess.Popen[str]) -> None:
        if process.poll() is None:
            process.kill()
        process.communicate()

    def finish(self, process: subprocess.Popen[str]) -> tuple[int, str, str]:
        try:
            stdout, stderr = process.communicate(timeout=HARD_TIMEOUT)
        except subprocess.TimeoutExpired:
            self.fail(f"fake-bob was still running after {HARD_TIMEOUT} seconds")
        return process.returncode, stdout, stderr

    def start_dry_run(self, **env: str) -> subprocess.Popen[str]:
        return self.start(
            *("capture", "--dry-run", "--no-clip", "--format", "json", "--", "Draft"),
            FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE=FIRST_FIXTURE,
            FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE=NEXT_FIXTURE,
            **env,
        )

    def assert_refused(self, process: subprocess.Popen[str], lock: Path, reason: str) -> None:
        code, stdout, stderr = self.finish(process)
        self.assertEqual(code, LOCK_REFUSED, stderr)
        self.assertEqual(stdout, "")
        self.assertEqual(len(stderr.splitlines()), 1, stderr)
        self.assertIn(str(lock), stderr)
        self.assertIn(reason, stderr)

    def assert_records(self, count: int) -> list[str]:
        lines = self.record.read_text(encoding="utf-8").splitlines()
        keys = [line.partition("=")[0] for line in lines]
        self.assertEqual(keys, list(RECORD_KEYS) * count)
        return [line.partition("=")[2] for line in lines[:: len(RECORD_KEYS)]]

    def test_missing_record_folder_exits_promptly(self) -> None:
        self.scratch.rmdir()
        self.assert_refused(self.start("--version"), self.record_lock, "folder no longer exists")
        self.assertFalse(self.scratch.exists())

    def test_record_folder_deleted_while_waiting_exits_promptly(self) -> None:
        self.record_lock.symlink_to(str(os.getpid()))
        process = self.start("--version")
        time.sleep(0.5)
        self.assertIsNone(process.poll(), "fake-bob did not wait for a live holder")
        shutil.rmtree(self.scratch)
        self.assert_refused(process, self.record_lock, "folder no longer exists")

    def test_live_record_holder_times_out(self) -> None:
        self.record_lock.symlink_to(str(os.getpid()))
        process = self.start("--version", FAKE_BOB_LOCK_TIMEOUT_SECONDS="1")
        self.assert_refused(process, self.record_lock, "after 1 seconds")
        self.assertEqual(os.readlink(self.record_lock), str(os.getpid()))
        self.assertFalse(self.record.exists())

    def test_dead_record_holder_is_reclaimed(self) -> None:
        self.record_lock.symlink_to(str(dead_pid()))
        code, _, stderr = self.finish(self.start("--version"))
        self.assertEqual(code, 0, stderr)
        self.assertEqual(self.assert_records(1), ["--version"])
        self.assertFalse(self.record_lock.is_symlink())

    def test_concurrent_calls_record_complete_blocks(self) -> None:
        processes = [self.start("--version", f"call-{number}") for number in range(12)]
        for process in processes:
            code, _, stderr = self.finish(process)
            self.assertEqual(code, 0, stderr)
        expected = sorted(f"--version call-{number}" for number in range(12))
        self.assertEqual(sorted(self.assert_records(12)), expected)
        self.assertFalse(self.record_lock.is_symlink())

    def test_dead_sequence_holder_is_reclaimed(self) -> None:
        self.sequence_lock.symlink_to(str(dead_pid()))
        for count, fixture in enumerate((FIRST_FIXTURE, NEXT_FIXTURE), start=1):
            code, stdout, stderr = self.finish(self.start_dry_run())
            self.assertEqual(code, 0, stderr)
            self.assertEqual(stdout, (FAKE_BOB.parent / fixture).read_text(encoding="utf-8"))
            self.assertEqual(self.sequence.read_text(encoding="utf-8"), f"{count}\n")
            self.assertFalse(self.sequence_lock.is_symlink())

    def test_live_sequence_holder_times_out(self) -> None:
        self.sequence_lock.symlink_to(str(os.getpid()))
        process = self.start_dry_run(FAKE_BOB_LOCK_TIMEOUT_SECONDS="1")
        self.assert_refused(process, self.sequence_lock, "after 1 seconds")
        self.assertEqual(os.readlink(self.sequence_lock), str(os.getpid()))
        self.assertFalse(self.sequence.exists())
        self.assertFalse(self.record_lock.is_symlink())

    def test_ci_and_just_run_this_test(self) -> None:
        command = "python3 -B Scripts/test_fake_bob_locks.py"
        for path in (REPO / ".github" / "workflows" / "ci.yml", REPO / "justfile"):
            wired = command in path.read_text(encoding="utf-8")
            self.assertTrue(wired, f"{path} does not run {command}")


if __name__ == "__main__":
    unittest.main()
