#!/usr/bin/env python3
"""Offline tests for Scripts/build-version; never touch the live checkout's git."""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parent
REPO = SCRIPTS.parent
SCRIPT_NAME = "build-version"
INFO_PLIST = """\
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleShortVersionString</key>
  <string>{base}</string>
  <key>CFBundleVersion</key>
  <string>1</string>
</dict>
</plist>
"""

GIT_ISOLATION = {
    "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_CONFIG_GLOBAL": "/dev/null",
    "GIT_CONFIG_SYSTEM": "/dev/null",
    "GIT_TERMINAL_PROMPT": "0",
    "GIT_AUTHOR_NAME": "Build Version Test",
    "GIT_AUTHOR_EMAIL": "build-version@example.test",
    "GIT_COMMITTER_NAME": "Build Version Test",
    "GIT_COMMITTER_EMAIL": "build-version@example.test",
}


def real_git() -> str:
    path = shutil.which("git")
    if not path:
        raise RuntimeError("git is required to test Scripts/build-version")
    return path


class BuildVersionTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="mac-build-version-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name) / "home"
        self.home.mkdir()
        self.env = os.environ.copy()
        self.env.update(GIT_ISOLATION)
        self.env["HOME"] = str(self.home)
        for key in (
            "GIT_DIR",
            "GIT_WORK_TREE",
            "GIT_INDEX_FILE",
            "GIT_OBJECT_DIRECTORY",
            "GIT_ALTERNATE_OBJECT_DIRECTORIES",
            "GIT_COMMON_DIR",
            "GIT_PREFIX",
        ):
            self.env.pop(key, None)

    def seed(self, root: Path, base: str = "0.1.0") -> None:
        (root / "Scripts").mkdir(parents=True)
        (root / "Resources").mkdir()
        (root / "Sources").mkdir()
        shutil.copy(SCRIPTS / SCRIPT_NAME, root / "Scripts" / SCRIPT_NAME)
        script = root / "Scripts" / SCRIPT_NAME
        script.chmod(script.stat().st_mode | stat.S_IEXEC)
        (root / "Resources" / "Info.plist").write_text(
            INFO_PLIST.format(base=base), encoding="utf-8"
        )
        (root / "Sources" / ".keep").write_text("keep\n", encoding="utf-8")

    def git(self, root: Path, *args: str, **kwargs) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [real_git(), "-c", "init.defaultBranch=main", *args],
            cwd=root,
            env=self.env,
            text=True,
            capture_output=True,
            check=kwargs.get("check", True),
        )

    def commit(self, root: Path, message: str, *, files: list[str] | None = None) -> str:
        if files:
            self.git(root, "add", "--", *files)
        else:
            self.git(root, "add", "-A")
        self.git(root, "commit", "-m", message)
        return self.git(root, "rev-parse", "HEAD").stdout.strip()

    def init_repo(self, name: str = "repo", *, commits: int = 1, base: str = "0.1.0") -> Path:
        root = Path(self.temp.name) / name
        root.mkdir()
        self.seed(root, base=base)
        self.git(root, "init")
        self.git(root, "config", "user.name", GIT_ISOLATION["GIT_AUTHOR_NAME"])
        self.git(root, "config", "user.email", GIT_ISOLATION["GIT_AUTHOR_EMAIL"])
        self.git(root, "config", "commit.gpgsign", "false")
        for i in range(commits):
            extra = root / "Sources" / f"file{i}.txt"
            extra.write_text(f"commit {i}\n", encoding="utf-8")
            self.commit(root, f"c{i}")
        return root

    def run_script(
        self, root: Path, *args: str, env: dict[str, str] | None = None
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [str(root / "Scripts" / SCRIPT_NAME), *args],
            cwd=root,
            env=env or self.env,
            text=True,
            capture_output=True,
            check=False,
        )

    def identity(self, root: Path, *args: str) -> str:
        result = self.run_script(root, *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        self.assertTrue(result.stdout.endswith("\n"), result.stdout)
        return result.stdout[:-1]

    def short(self, sha: str, length: int = 7) -> str:
        return sha[:length]

    def test_clean_untagged_uses_total_commit_count(self) -> None:
        root = self.init_repo(commits=3)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        self.assertEqual(
            self.identity(root), f"0.1.0+3.g{self.short(sha)}"
        )
        self.assertEqual(self.identity(root, "--commit"), sha)
        self.assertEqual(self.identity(root, "--count"), "3")

    def test_dirty_tracked_change(self) -> None:
        root = self.init_repo(commits=2)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        (root / "Sources" / "file1.txt").write_text("edited\n", encoding="utf-8")
        self.assertEqual(
            self.identity(root), f"0.1.0+2.g{self.short(sha)}.dirty"
        )

    def test_untracked_under_sources_is_dirty(self) -> None:
        root = self.init_repo(commits=1)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        (root / "Sources" / "new.swift").write_text("let x = 1\n", encoding="utf-8")
        self.assertEqual(
            self.identity(root), f"0.1.0+1.g{self.short(sha)}.dirty"
        )

    def test_untracked_outside_sources_is_clean(self) -> None:
        root = self.init_repo(commits=1)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        (root / "notes.txt").write_text("scratch\n", encoding="utf-8")
        (root / "Tests").mkdir()
        (root / "Tests" / "extra.py").write_text("print(1)\n", encoding="utf-8")
        self.assertEqual(
            self.identity(root), f"0.1.0+1.g{self.short(sha)}"
        )

    def test_no_git_is_unstamped(self) -> None:
        root = Path(self.temp.name) / "copy"
        root.mkdir()
        self.seed(root)
        self.assertEqual(self.identity(root), "0.1.0+unstamped")
        self.assertEqual(self.identity(root, "--commit"), "")
        self.assertEqual(self.identity(root, "--count"), "")

    def test_nested_copy_inside_another_checkout_is_unstamped(self) -> None:
        outer = Path(self.temp.name) / "outer"
        outer.mkdir()
        self.git(outer, "init")
        (outer / "README").write_text("outer\n", encoding="utf-8")
        self.git(outer, "add", "README")
        self.git(outer, "config", "user.name", GIT_ISOLATION["GIT_AUTHOR_NAME"])
        self.git(outer, "config", "user.email", GIT_ISOLATION["GIT_AUTHOR_EMAIL"])
        self.git(outer, "commit", "-m", "outer")
        nested = outer / "vendor" / "bob-mac-capture"
        nested.mkdir(parents=True)
        self.seed(nested)
        self.assertEqual(self.identity(nested), "0.1.0+unstamped")

    def test_linked_worktree_matches_main_checkout(self) -> None:
        root = self.init_repo(commits=2, name="main-wt")
        worktree = Path(self.temp.name) / "linked-wt"
        self.git(root, "worktree", "add", str(worktree))
        self.assertEqual(self.identity(root), self.identity(worktree))
        self.assertEqual(
            self.identity(root, "--commit"), self.identity(worktree, "--commit")
        )

    def test_lightweight_tag_at_head_is_bare_version(self) -> None:
        root = self.init_repo(commits=2)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        self.git(root, "tag", "v0.1.0")
        self.assertEqual(self.identity(root), "0.1.0")
        self.assertEqual(self.identity(root, "--commit"), sha)
        self.assertEqual(self.identity(root, "--count"), "2")

    def test_annotated_tag_at_head_is_bare_version(self) -> None:
        root = self.init_repo(commits=1, name="annotated")
        self.git(root, "tag", "-a", "v0.1.0", "-m", "release")
        self.assertEqual(self.identity(root), "0.1.0")

    def test_dirty_at_tag_keeps_zero_count(self) -> None:
        root = self.init_repo(commits=1)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        self.git(root, "tag", "v0.1.0")
        (root / "Sources" / "file0.txt").write_text("dirty\n", encoding="utf-8")
        self.assertEqual(
            self.identity(root), f"0.1.0+0.g{self.short(sha)}.dirty"
        )

    def test_tag_distance_after_v_base(self) -> None:
        root = self.init_repo(commits=1)
        self.git(root, "tag", "v0.1.0")
        (root / "Sources" / "later.txt").write_text("later\n", encoding="utf-8")
        sha = self.commit(root, "after tag")
        self.assertEqual(
            self.identity(root), f"0.1.0+1.g{self.short(sha)}"
        )
        self.assertEqual(self.identity(root, "--count"), "2")

    def test_tag_that_is_not_an_ancestor_omits_count(self) -> None:
        root = self.init_repo(commits=1, name="orphan")
        self.git(root, "tag", "v0.1.0")
        self.git(root, "checkout", "--orphan", "other")
        # Orphan checkout keeps the files staged from the previous tree on some
        # git versions; write a distinct commit that does not contain v0.1.0.
        for path in root.iterdir():
            if path.name == ".git":
                continue
            if path.is_dir():
                shutil.rmtree(path)
            else:
                path.unlink()
        self.seed(root)
        (root / "Sources" / "other.txt").write_text("other\n", encoding="utf-8")
        sha = self.commit(root, "unrelated")
        self.assertEqual(
            self.identity(root), f"0.1.0+g{self.short(sha)}"
        )
        self.assertEqual(self.identity(root, "--count"), "1")

    def test_any_v_tag_switches_off_total_count_when_v_base_missing(self) -> None:
        root = self.init_repo(commits=3)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        self.git(root, "tag", "v0.0.1")
        self.assertEqual(
            self.identity(root), f"0.1.0+g{self.short(sha)}"
        )
        self.assertEqual(self.identity(root, "--count"), "3")

    def test_shallow_clone_omits_count(self) -> None:
        root = self.init_repo(commits=4, name="full")
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        shallow = Path(self.temp.name) / "shallow"
        self.git(
            root,
            "clone",
            "--depth",
            "1",
            f"file://{root}",
            str(shallow),
        )
        self.assertEqual(
            self.identity(shallow), f"0.1.0+g{self.short(sha)}"
        )
        self.assertEqual(self.identity(shallow, "--commit"), sha)
        self.assertEqual(self.identity(shallow, "--count"), "")

    def test_sha_is_sliced_to_seven_characters(self) -> None:
        root = self.init_repo(commits=1)
        sha = self.git(root, "rev-parse", "HEAD").stdout.strip()
        version = self.identity(root)
        self.assertIn(f".g{sha[:7]}", version)
        self.assertNotIn(sha[:8], version)

    def test_always_exits_zero_when_git_fails(self) -> None:
        root = self.init_repo(commits=1)
        bin_dir = Path(self.temp.name) / "bin"
        bin_dir.mkdir()
        stub = bin_dir / "git"
        stub.write_text("#!/bin/sh\nexit 127\n", encoding="utf-8")
        stub.chmod(stub.stat().st_mode | stat.S_IEXEC)
        env = self.env.copy()
        env["PATH"] = os.pathsep.join((str(bin_dir), "/usr/bin", "/bin"))
        result = self.run_script(root, env=env)
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "0.1.0+unstamped\n")

    def test_git_is_called_with_no_optional_locks(self) -> None:
        root = self.init_repo(commits=1)
        bin_dir = Path(self.temp.name) / "wrap"
        bin_dir.mkdir()
        log_path = Path(self.temp.name) / "git.log"
        wrapper = bin_dir / "git"
        wrapper.write_text(
            "#!/usr/bin/env bash\n"
            f"printf '%s\\n' \"$*\" >> '{log_path}'\n"
            f"exec '{real_git()}' \"$@\"\n",
            encoding="utf-8",
        )
        wrapper.chmod(wrapper.stat().st_mode | stat.S_IEXEC)
        env = self.env.copy()
        env["PATH"] = f"{bin_dir}{os.pathsep}{env.get('PATH', '')}"
        result = self.run_script(root, env=env)
        self.assertEqual(result.returncode, 0, result.stderr)
        logged = log_path.read_text(encoding="utf-8")
        self.assertIn("--no-optional-locks", logged)
        for line in logged.splitlines():
            if line.split()[:1] == ["--no-optional-locks"] or "--no-optional-locks" in line:
                break
        else:
            self.fail(f"git was invoked without --no-optional-locks:\n{logged}")

    def test_ci_workflow_fetches_full_history_and_runs_this_test(self) -> None:
        workflow = (REPO / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
        self.assertIn("fetch-depth: 0", workflow)
        self.assertIn("python3 -B Scripts/test_build_version.py", workflow)
        justfile = (REPO / "justfile").read_text(encoding="utf-8")
        self.assertIn("python3 -B Scripts/test_build_version.py", justfile)


if __name__ == "__main__":
    unittest.main()
