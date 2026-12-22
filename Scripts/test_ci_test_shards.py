#!/usr/bin/env python3
"""Offline behavior tests for Scripts/ci-test-shards; never invoke the real Swift."""

from __future__ import annotations

import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

SCRIPTS = Path(__file__).resolve().parent
LOADER = importlib.machinery.SourceFileLoader("ci_test_shards", str(SCRIPTS / "ci-test-shards"))
SPEC = importlib.util.spec_from_loader("ci_test_shards", LOADER)
SHARDS = importlib.util.module_from_spec(SPEC)
sys.modules["ci_test_shards"] = SHARDS
LOADER.exec_module(SHARDS)

SLOW = [f"AppTests.Slow/test{name}" for name in ("One", "Two")]
REST = [
    "AppTests.SlowPanel/testOne",  # Not Slow: only the prefix matches.
    "AppTests.Quick/testOne",
    "MyAppTests.Slow/testOne",  # Not Slow: another module.
    "CoreTests.Brand_New/testOne",
]
TESTS = [REST[0], SLOW[0], REST[1], SLOW[1], REST[2], REST[3]]

# Stands in for xcode-swift.sh: lists TESTS and "runs" them in XCTest's log format.
FAKE_SWIFT = r'''
import json, os, pathlib, re, subprocess, sys, time
root = pathlib.Path(os.environ["FAKE_ROOT"])
plan = json.loads((root / "plan.json").read_text())
args = sys.argv[1:]
if args == ["test", "list", "--skip-build"]:
    print("\n".join(plan["tests"]) + plan.get("list_noise", ""))
    sys.exit(plan.get("list_status", 0))
assert args[:3] == ["test", "--skip-build", "--filter"] and len(args) == 4, args
with (root / "filters.jsonl").open("a") as log:
    log.write(json.dumps(args[3]) + "\n")
status = 0
for test in plan["tests"]:
    if not re.search(args[3], test):
        continue
    name = "-[" + test.replace("/", " ") + "]"
    outcome = plan.get("outcomes", {}).get(test, "passed")
    print(f"Test Case '{name}' started.", flush=True)
    if outcome == "hang":
        time.sleep(60)
    if outcome == "leave-child":
        subprocess.Popen(["sleep", "20"])
        outcome = "passed"
    if outcome == "lost":
        continue
    sys.stdout.write("\x1b[1munfinished line ")
    print(f"Test Case '{name}' {outcome} (0.250 seconds).", flush=True)
    if outcome == "failed":
        status = 3
print("\t Executed some tests", file=sys.stderr)
sys.exit(status)
'''


class ShardTestCase(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.shards = self.root / "shards"
        self.samples = self.root / "samples"
        (self.root / "swift.py").write_text(FAKE_SWIFT)
        self.list = self.root / "test-shard-1.txt"
        self.list.write_text("# Slow classes\n\nAppTests.Slow\n")
        self.plan()
        for patch in (
            mock.patch.object(SHARDS, "SWIFT", (sys.executable, str(self.root / "swift.py"))),
            mock.patch.object(SHARDS, "CLASS_LIST", self.list),
            mock.patch.dict(os.environ, {"FAKE_ROOT": str(self.root)}),
        ):
            patch.start()
            self.addCleanup(patch.stop)

    def plan(self, **plan: object) -> None:
        (self.root / "plan.json").write_text(json.dumps({"tests": TESTS, **plan}))

    def call(self, *args: object) -> tuple[int, str]:
        raw = io.BytesIO()
        out = io.TextIOWrapper(raw, encoding="utf-8", write_through=True)
        with contextlib.redirect_stdout(out):
            code = SHARDS.main([str(arg) for arg in args])
        return code, raw.getvalue().decode()

    def run_shard(self, shard: int) -> tuple[int, str]:
        return self.call(
            "run", shard, "--output", self.shards / f"test-shard-{shard}",
            "--hang-samples", self.samples,
        )

    def run_both(self) -> None:
        self.assertEqual([self.run_shard(shard)[0] for shard in (1, 2)], [0, 0])

    def report(self, shard: int) -> dict:
        return json.loads((self.shards / f"test-shard-{shard}" / "report.json").read_text())

    def edit(self, shard: int, **changes: object) -> None:
        path = self.shards / f"test-shard-{shard}" / "report.json"
        path.write_text(json.dumps({**self.report(shard), **changes}))

    def ran(self, shard: int) -> list[str]:
        return [test for test, _, _ in self.report(shard)["results"]]

    def filters(self) -> list[str]:
        return [json.loads(line) for line in (self.root / "filters.jsonl").read_text().splitlines()]

    def assert_check_fails(self, *expected: str) -> None:
        code, out = self.call("check", self.shards)
        self.assertEqual(code, 1, out)
        self.assertNotIn("exactly once", out)
        for text in expected:
            # The CI gate shows only log lines that start this way.
            self.assertRegex(out, rf"(?m)^error: .*{re.escape(text)}")


class RunTests(ShardTestCase):
    def test_both_shards_run_every_test_once(self) -> None:
        self.run_both()
        self.assertEqual(self.ran(1), SLOW)
        self.assertEqual(self.ran(2), REST)
        self.assertEqual(self.report(1)["discovered"], TESTS)
        code, out = self.call("check", self.shards)
        self.assertEqual(code, 0, out)
        self.assertIn("shard 1: 2 tests, 0 s", out)
        self.assertIn("shard 2: 4 tests, 1 s", out)
        self.assertIn("skipped by XCTest: 0", out)
        self.assertIn("all 6 discovered tests ran exactly once", out)

    def test_failure_keeps_status_output_and_report(self) -> None:
        self.plan(outcomes={SLOW[0]: "failed"})
        code, out = self.run_shard(1)
        self.assertEqual(code, 3)
        self.assertIn("Test Case '-[AppTests.Slow testOne]' failed", out)
        self.assertIn("Executed some tests", out)
        self.assertEqual(self.report(1)["status"], 3)
        self.assertEqual(self.ran(1), SLOW)
        self.assertEqual(self.run_shard(2)[0], 0)
        self.assert_check_fails("shard 1 exited 3")

    def test_large_shards_run_in_batches_even_after_a_failure(self) -> None:
        self.plan(outcomes={REST[0]: "failed"})
        with mock.patch.object(SHARDS, "MAX_ID_BYTES", 60):
            code, out = self.run_shard(2)
        self.assertEqual(code, 3)
        self.assertIn("4 of 6 tests in 2 batch(es)", out)
        self.assertEqual(len(self.filters()), 2)
        self.assertEqual(self.ran(2), REST)

    def test_batches_keep_classes_whole_and_within_the_limit(self) -> None:
        tests = [f"M.C{c}/test{t}" for t in range(3) for c in range(5)]
        groups = SHARDS.batches(tests, 70)
        self.assertEqual([len(group) for group in groups], [2, 2, 1])
        self.assertEqual(sum(groups, []), [f"M.C{c}" for c in range(5)])
        # One class over the limit still runs, alone.
        self.assertEqual(SHARDS.batches(["M.A/t", "M.Big/" + "t" * 99, "M.Z/t"], 20),
                         [["M.A"], ["M.Big"], ["M.Z"]])

    def test_watchdog_samples_the_hang_and_covers_all_batches(self) -> None:
        self.plan(outcomes={REST[1]: "hang"})
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        for name, body in {
            "pgrep": "echo 4242",
            "pkill": f"echo \"$@\" > {self.root}/pkill.log",
            "sudo": "exit 1",
            "sample": "echo \"stuck in testOne\" > \"$4\"",
        }.items():
            (bin_dir / name).write_text(f"#!/bin/sh\n{body}\n")
            (bin_dir / name).chmod(0o755)
        path = f"{bin_dir}{os.pathsep}{os.environ['PATH']}"
        started = time.monotonic()
        with mock.patch.dict(os.environ, {"PATH": path}), \
                mock.patch.object(SHARDS, "WATCHDOG_SECONDS", 1.5), \
                mock.patch.object(SHARDS, "MAX_ID_BYTES", 60):
            code, out = self.run_shard(2)
        self.assertLess(time.monotonic() - started, 15)
        self.assertNotEqual(code, 0)
        self.assertEqual(
            len(re.findall(r"::error::swift test ran longer than .* sampling xctest", out)), 1)
        self.assertIn("stuck in testOne", out)
        self.assertTrue((self.samples / "xctest-4242.txt").is_file())
        self.assertEqual((self.root / "pkill.log").read_text().split(), ["-x", "xctest"])
        self.assertEqual(len(self.filters()), 1)
        self.assertEqual(self.ran(2), REST[:1])
        self.assertNotEqual(self.report(2)["status"], 0)

    def test_leftover_child_holding_the_output_does_not_block_exit(self) -> None:
        self.plan(outcomes={SLOW[1]: "leave-child"})
        driver = (
            "import importlib.machinery, importlib.util, pathlib, sys\n"
            "script, swift, classes, *args = sys.argv[1:]\n"
            "loader = importlib.machinery.SourceFileLoader('shards', script)\n"
            "module = importlib.util.module_from_spec(\n"
            "    importlib.util.spec_from_loader('shards', loader))\n"
            "sys.modules['shards'] = module\n"
            "loader.exec_module(module)\n"
            "module.SWIFT = (sys.executable, swift)\n"
            "module.CLASS_LIST = pathlib.Path(classes)\n"
            "module.DRAIN_SECONDS = 1\n"
            "sys.exit(module.main(args))\n"
        )
        output = self.shards / "test-shard-1"
        started = time.monotonic()
        # A file, so that this test does not wait for the leftover child either.
        with (self.root / "out.txt").open("wb") as out:
            done = subprocess.run(
                [sys.executable, "-B", "-c", driver, str(SCRIPTS / "ci-test-shards"),
                 str(self.root / "swift.py"), str(self.list), "run", "1",
                 "--output", str(output), "--hang-samples", str(self.samples)],
                stdout=out, stderr=out, timeout=30, check=False)
        self.assertEqual(done.returncode, 0, (self.root / "out.txt").read_text())
        self.assertLess(time.monotonic() - started, 10)
        self.assertEqual(self.ran(1), SLOW)

    def test_refuses_an_empty_shard_and_an_unusable_list(self) -> None:
        for plan, message in (
            ({"tests": REST}, "shard 1 has no tests"),
            ({"tests": []}, "found no tests"),
            ({"tests": [*TESTS, TESTS[0]]}, "repeated AppTests.SlowPanel/testOne"),
            ({"list_noise": "\nAppTests.Modern/works()"}, "Swift Testing is not supported"),
            ({"list_status": 4}, "exited 4"),
        ):
            with self.subTest(message=message):
                self.plan(**plan)
                code, out = self.run_shard(1)
                self.assertEqual(code, 1)
                self.assertRegex(out, rf"(?m)^error: .*{re.escape(message)}")
        self.assertFalse((self.root / "filters.jsonl").exists())

    def test_refuses_a_malformed_class_list(self) -> None:
        for text, message in (
            ("Slow\n", "not a Module.Class name: 'Slow'"),
            ("AppTests.Slow/testOne\n", "not a Module.Class name"),
            ("AppTests.Slow\nAppTests.Slow\n", "listed 2 times"),
        ):
            with self.subTest(text=text):
                self.list.write_text(text)
                code, out = self.run_shard(1)
                self.assertEqual(code, 1)
                self.assertIn(message, out)

    def test_checked_in_class_list_is_readable(self) -> None:
        path = SCRIPTS.parent / ".github" / "test-shard-1.txt"
        self.assertTrue(SHARDS.read_class_list(path))


class CheckTests(ShardTestCase):
    def setUp(self) -> None:
        super().setUp()
        self.run_both()

    def test_skips_count_as_run_and_are_listed(self) -> None:
        self.plan(outcomes={REST[1]: "skipped"})
        self.run_both()
        code, out = self.call("check", self.shards)
        self.assertEqual(code, 0, out)
        self.assertIn("skipped by XCTest: 1: AppTests.Quick/testOne", out)

    def test_listed_class_without_tests_is_only_a_note(self) -> None:
        self.list.write_text("AppTests.Slow\nAppTests.Deleted\n")
        code, out = self.call("check", self.shards)
        self.assertEqual(code, 0, out)
        self.assertIn("lists classes with no tests: AppTests.Deleted", out)

    def test_lost_test_fails_although_swift_exited_zero(self) -> None:
        self.plan(outcomes={REST[3]: "lost"})
        self.assertEqual(self.run_shard(2)[0], 0)
        self.assert_check_fails("shard 2: 1 never finished: CoreTests.Brand_New/testOne")

    def test_repeated_test_fails(self) -> None:
        results = self.report(1)["results"]
        self.edit(1, results=[*results, results[0]])
        self.assert_check_fails("shard 1: 1 ran more than once: AppTests.Slow/testOne")

    def test_test_in_both_shards_fails(self) -> None:
        self.edit(2, results=self.report(2)["results"] + self.report(1)["results"][:1])
        self.assert_check_fails(
            "shard 2: 1 ran but belong to the other shard: AppTests.Slow/testOne")

    def test_different_discovery_fails(self) -> None:
        self.edit(2, discovered=TESTS[:-1])
        self.assert_check_fails("discovered different tests: CoreTests.Brand_New/testOne")

    def test_every_problem_is_reported(self) -> None:
        self.edit(1, results=[], status=1)
        self.edit(2, results=[])
        self.assert_check_fails("shard 1 exited 1", "shard 1: 2 never", "shard 2: 4 never")

    def test_empty_shard_fails(self) -> None:
        self.list.write_text("AppTests.Other\n")
        self.assert_check_fails("shard 1 has no tests")

    def test_missing_or_malformed_report_fails(self) -> None:
        path = self.shards / "test-shard-2" / "report.json"
        for text in ("", "[]", '{"status": 0}', '{"status": 0, "discovered": [], "results": [1]}'):
            with self.subTest(text=text):
                path.write_text(text)
                self.assert_check_fails("cannot read")
        path.unlink()
        self.assert_check_fails("cannot read")


class CombineTests(ShardTestCase):
    def render(self, shard: int, name: str, data: bytes) -> None:
        path = self.shards / f"test-shard-{shard}" / "render-fixtures" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def test_merges_both_shards_under_their_own_names(self) -> None:
        self.render(1, "agenda-light.png", b"1")
        self.render(2, "refs/browse.png", b"2")
        self.render(1, "same.png", b"3")
        self.render(2, "same.png", b"3")
        output = self.root / "combined"
        self.assertEqual(self.call("combine", self.shards, output)[0], 0)
        found = {str(p.relative_to(output)): p.read_bytes()
                 for p in output.rglob("*") if p.is_file()}
        self.assertEqual(
            found, {"agenda-light.png": b"1", "refs/browse.png": b"2", "same.png": b"3"})

    def test_refuses_two_different_images_with_one_name(self) -> None:
        self.render(1, "card.png", b"1")
        self.render(2, "card.png", b"2")
        code, out = self.call("combine", self.shards, self.root / "combined")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"(?m)^error: .*card\.png")


if __name__ == "__main__":
    unittest.main()
