#!/usr/bin/env python3
"""Generate the start-now ribbon fixture from a real, read-only Bob query.

Run with `BOB_BIN=/path/to/current/bob BOB_CLI_DIR=/path/to/bob-cli
python3 Scripts/generate-agenda-day-ribbon-start-now-fixture.py`. The isolated
vault and pinned BOB_NOW make the projection repeatable; Bob writes no vault data.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


REPO_ROOT = Path(__file__).resolve().parents[1]
FIXTURE_NAME = "agenda-day-ribbon-start-now.json"
README_NAME = "agenda-day-ribbon-start-now.README.md"
PINNED_NOW = "2026-08-28 09:10:00"
STABLE_ROOT = "/tmp/bob-mac-capture-start-now-fixture"


def main() -> None:
    bob_bin = os.environ.get("BOB_BIN") or shutil.which("bob")
    if not bob_bin or not Path(bob_bin).is_file():
        raise SystemExit("Set BOB_BIN to an executable built from the current bob-cli source.")
    cli_dir = os.environ.get("BOB_CLI_DIR")
    if not cli_dir or not (Path(cli_dir) / "src/native/day_span/start_now.rs").is_file():
        raise SystemExit("Set BOB_CLI_DIR to the bob-cli checkout that implements start_now.")
    cli_status = subprocess.run(
        ["git", "-C", cli_dir, "status", "--porcelain"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    if cli_status.strip():
        raise SystemExit("BOB_CLI_DIR has uncommitted changes; build from a clean revision.")
    cli_revision = subprocess.run(
        ["git", "-C", cli_dir, "rev-parse", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()

    with tempfile.TemporaryDirectory(prefix="bob-mac-capture-start-now-fixture-") as scratch:
        root = Path(scratch)
        vault = root / "vault"
        day_file = vault / "2026" / "20260828.md"
        day_file.parent.mkdir(parents=True)
        for name in ("config", "state", "cache"):
            (root / name).mkdir()
        config_file = root / "config.yml"
        config_file.write_text("")
        day_file.write_text(
            "## Pomodoros\n"
            "- [x] (**0700-0730** [t:: 30m]) — PLAN\n"
            "- [x] (**0800-0830** [t:: 30m]) — BUILD\n"
        )

        env = {
            "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
            "HOME": scratch,
            "XDG_CONFIG_HOME": str(root / "config"),
            "XDG_STATE_HOME": str(root / "state"),
            "XDG_CACHE_HOME": str(root / "cache"),
            "BOB_CONFIG_FILE": str(config_file),
            "BOB_DIR": str(vault),
            "BOB_DAY_FILE": str(day_file),
            "BOB_NOW": PINNED_NOW,
        }
        result = subprocess.run(
            [bob_bin, "capture-pomodoros", "--tasks", "--format", "json"],
            check=True,
            capture_output=True,
            text=True,
            env=env,
        )

    payload = json.loads(result.stdout)
    day_span = payload.get("day_span")
    if not isinstance(day_span, dict) or day_span.get("state") != "open_gap":
        raise SystemExit("Bob did not return an open-gap day_span for the pinned fixture.")
    start_now = day_span.get("start_now")
    if not isinstance(start_now, dict) or not start_now.get("steps"):
        raise SystemExit("Bob output has no day_span.start_now steps; build current bob-cli first.")

    def stabilize(value: object) -> object:
        if isinstance(value, str):
            return value.replace(scratch, STABLE_ROOT)
        if isinstance(value, list):
            return [stabilize(item) for item in value]
        if isinstance(value, dict):
            return {key: stabilize(item) for key, item in value.items()}
        return value

    fixture_path = REPO_ROOT / "Tests" / "Fixtures" / FIXTURE_NAME
    fixture_path.write_text(
        json.dumps(stabilize(payload), ensure_ascii=False, indent=2) + "\n"
    )
    version = subprocess.run(
        [bob_bin, "--version"], check=True, capture_output=True, text=True, env=env
    ).stdout.strip()
    (REPO_ROOT / "Tests" / "Fixtures" / README_NAME).write_text(
        "# Start-now day ribbon fixture\n\n"
        f"Generated from `{version}` at bob-cli `{cli_revision}` with\n"
        f"`BOB_NOW={PINNED_NOW}` by\n"
        "`Scripts/generate-agenda-day-ribbon-start-now-fixture.py`. The command\n"
        "reads an isolated scratch vault; the fixture preserves Bob's JSON output\n"
        f"with the scratch root normalized to `{STABLE_ROOT}`.\n"
    )
    print(f"Generated {fixture_path.name} from {version} at BOB_NOW={PINNED_NOW}")


if __name__ == "__main__":
    main()
