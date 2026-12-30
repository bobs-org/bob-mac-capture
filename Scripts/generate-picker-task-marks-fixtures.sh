#!/usr/bin/env bash
# Record how Bob sends Obsidian agent marks on every task picker, scoped Go To,
# and capture-related matches. Uses a throwaway vault and config so the fixture
# is reproducible and touches no real vault files.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-picker-marks-fixture.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT

python3 - "$bob_bin" "$scratch_root" "$repo_root/Tests/Fixtures/picker-task-marks.json" <<'PY'
import json
import os
import pathlib
import subprocess
import sys

bob_bin, scratch, destination = sys.argv[1:]
root = pathlib.Path(scratch)
vault = root / "vault"
stable_root = "/tmp/bob-mac-capture-picker-marks-fixture"
day = "2026/20261102.md"
long_title = ("Keep every word of a task title that runs past the old limit " * 5)[:249] + "."

CONFIG_YML = """\
timezone: UTC
agents:
  writer: apollo
  machines:
    - name: apollo
      label: rendezvous server
      color: orange
    - name: athena
      label: home server
      color: blue
"""

NOTES = {
    ".obsidian/plugins/obsidian-tasks-plugin/data.json": json.dumps(
        {
            "globalFilter": "#task",
            "statusSettings": {
                "coreStatuses": [
                    {"symbol": " ", "name": "Ready", "type": "TODO"},
                    {"symbol": "x", "name": "Done", "type": "DONE"},
                    {"symbol": "/", "name": "In Progress", "type": "IN_PROGRESS"},
                    {"symbol": "*", "name": "Next", "type": "ON_HOLD"},
                    {"symbol": "-", "name": "Canceled", "type": "CANCELLED"},
                ],
                "customStatuses": [
                    {"symbol": "?", "name": "Blocked", "type": "ON_HOLD"}
                ],
            },
        }
    ),
    "sase.md": f"""---
type: "[[area]]"
done_tasks: "[[done/sase_done]]"
---
# Tasks

- [ ] #task sase-281 decoy ^decoy
- [/] #task Answer agent review question [[agents/2026/sase-ask|🤖 sase-ask]] ^needs-you
- [/] #task Fix broken release pipeline [[agents/2026/sase-fail|🤖 sase-fail]] ^failed
- [/] #task Review clean picker refactor [[agents/2026/sase-rev|🤖 sase-rev]] ^review
- [/] #task Review thin picker patch [[agents/2026/sase-thin|🤖 sase-thin]] ^review-thin
- [/] #task Wait on dependency gate [[agents/2026/sase-held|🤖 sase-held]] ^held
- [*] #task Queue background worker [[agents/2026/sase-queue|🤖 sase-queue]] ^queued
- [/] #task {long_title} [[agents/2026/k3|🤖 sase-281]] ^running
- [/] #task Inspect stale heartbeat worker [[agents/2026/sase-stale|🤖 sase-stale]] ^checking
- [ ] #task Armed dispatch task #agent ^armed
- [/] #task Run on unknown cluster [[agents/2026/sase-mars|🤖 sase-mars]] ^unknown-machine
- [/] #task Logged run with live agent [[agents/2026/m9|🤖 m9]] ^logged-live
- [ ] #task Historical logged run only ^logged-only
- [ ] #task Plain unmarked task ^plain
- [x] #task Closed task with agent [[agents/2026/k3|🤖 sase-281]] [completion:: 2026-11-01] ^closed
""",
    "done/sase_done.md": (
        '---\nparent: "[[sase]]"\n---\n'
        "- [x] #task Archived step [completion:: 2026-10-20] ^archived\n"
    ),
    day: "## Pomodoros\n\n- [ ] (**0900-0930**) FIX\n  - [[sase#^decoy]]\n  - [[sase#^running]]\n",
    "agents/2026/sase-ask.md": (
        "---\nagent: sase-ask\nbead: sase-ask\nrun: run-ask\norigin: dispatch\n"
        "state: needs_you\ndispatch_host: apollo\nreason: Confirm deployment target\n"
        "evidence: 0\n---\n"
    ),
    "agents/2026/sase-fail.md": (
        "---\nagent: sase-fail\nbead: sase-fail\nrun: run-fail\norigin: dispatch\n"
        "state: failed\ndispatch_host: athena\nreason: Build exited 1\n"
        "evidence: 0\n---\n"
    ),
    "agents/2026/sase-rev.md": (
        "---\nagent: sase-rev\nbead: sase-rev\nrun: run-rev\norigin: dispatch\n"
        "state: review\ndispatch_host: athena\nevidence: 2\n---\n"
    ),
    "agents/2026/sase-thin.md": (
        "---\nagent: sase-thin\nbead: sase-thin\nrun: run-thin\norigin: dispatch\n"
        "state: review_thin\ndispatch_host: apollo\nevidence: 0\n---\n"
    ),
    "agents/2026/sase-held.md": (
        "---\nagent: sase-held\nbead: sase-held\nrun: run-held\norigin: dispatch\n"
        "state: held\ndispatch_host: apollo\nevidence: 0\n---\n"
    ),
    "agents/2026/sase-queue.md": (
        "---\nagent: sase-queue\nbead: sase-queue\nrun: run-queue\norigin: dispatch\n"
        "state: queued\ndispatch_host: athena\nevidence: 0\n---\n"
    ),
    "agents/2026/k3.md": (
        "---\nagent: k3\nbead: sase-281\nfor_bead: sase-7\nrun: run-k3\norigin: dispatch\n"
        "state: running\ndispatch_host: apollo\nstate_since: 2026-11-02T09:10:00Z\n"
        "observed_at: 2026-11-02T09:20:00Z\nevidence: 0\n---\n"
    ),
    "agents/2026/sase-stale.md": (
        "---\nagent: sase-stale\nbead: sase-stale\nrun: run-stale\norigin: dispatch\n"
        "state: running\ndispatch_host: athena\nstate_since: 2026-11-02T08:30:00Z\n"
        "observed_at: 2026-11-02T08:50:00Z\nevidence: 0\n---\n"
    ),
    "agents/2026/sase-mars.md": (
        "---\nagent: sase-mars\nbead: sase-mars\nrun: run-mars\norigin: dispatch\n"
        "state: running\ndispatch_host: mars\nstate_since: 2026-11-02T09:15:00Z\n"
        "observed_at: 2026-11-02T09:25:00Z\nevidence: 0\n---\n"
    ),
    "agents/2026/m9.md": (
        "---\nagent: m9\nbead: m9\nrun: run-m9\norigin: dispatch\n"
        "state: running\ndispatch_host: apollo\nstate_since: 2026-11-02T09:12:00Z\n"
        "observed_at: 2026-11-02T09:24:00Z\nevidence: 0\n---\n"
    ),
    "agents/2026/sase-150.md": (
        '---\nagent: sase-150\nbead: sase-150\ntask: "[[sase#^logged-live]]"\n'
        "state: accepted\nstate_since: 2026-11-01T18:00:00Z\n---\n"
    ),
    "agents/2026/sase-155.md": (
        '---\nagent: sase-155\nbead: sase-155\ntask: "[[sase#^logged-only]]"\n'
        "state: dropped\nstate_since: 2026-11-01T17:00:00Z\n---\n"
    ),
    "agents/2026/sase-160.md": (
        '---\nagent: sase-160\nbead: sase-160\ntask: "[[sase_done#^archived]]"\n'
        "state: accepted\nstate_since: 2026-10-20T12:00:00Z\n---\n"
    ),
}

for name, text in NOTES.items():
    path = vault / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)

config_path = root / "config.yml"
config_path.write_text(CONFIG_YML)
env = {
    "PATH": os.environ["PATH"],
    "HOME": str(root),
    "TZ": "UTC0",
    "BOB_DIR": str(vault),
    "BOB_DAY_FILE": str(vault / day),
    "BOB_NOW": "2026-11-02 09:30:00",
    "BOB_CONFIG_FILE": str(config_path),
    "XDG_CONFIG_HOME": str(root / "config"),
    "XDG_STATE_HOME": str(root / "state"),
    "XDG_CACHE_HOME": str(root / "cache"),
}


def bob(*args):
    result = subprocess.run([bob_bin, *args], env=env, text=True, capture_output=True)
    assert result.returncode == 0, (args, result.stdout, result.stderr)
    return json.loads(result.stdout.replace(scratch, stable_root))


def complete(draft, *flags):
    cursor = str(len(draft.encode()))
    return bob("capture-complete", "-c", cursor, "-f", "json", *flags, "--", draft)


def related(draft):
    return bob("capture-related", "-f", "json", "--", draft)


replies = {
    "active_task": complete("^"),
    "task_link": complete(":"),
    "task_goto": complete("", "-g", "tasks"),
    "task_goto_closed": complete("", "-g", "tasks", "-C"),
    "dependency": complete("&"),
    "blocked_task": complete("Create a report *"),
    "links_to": complete("~"),
    "links_to_closed": complete("~", "-C"),
    "linked_from": complete("~~"),
    "task_complete": complete("!"),
    "wikilink": complete("((", "-O"),
    "wikilink_closed": complete("((", "-C"),
    "pull_in_tasks": complete("((", "--links-only", "--task-links", "-O"),
    "block_id_link": complete("@sase:"),
    "block_id_goto": complete("@sase^"),
    "parent_task": complete("+"),
    "parent_task_note": complete("@sase+"),
    "project_task_move": complete("Make packet @sase^new@\n- ^"),
    "related_marked": related(
        "Answer agent review question @sase\n\n"
        "Review clean picker refactor @sase\n\n"
        "Armed dispatch task @sase\n\n"
        "Closed task with agent @sase"
    ),
}

for name, reply in replies.items():
    if name.endswith("_closed"):
        assert '"marks"' not in json.dumps(reply), f"closed reply should omit marks: {name}"
    else:
        assert '"marks"' in json.dumps(reply), f"missing marks in {name}"

pathlib.Path(destination).write_text(
    json.dumps(replies, ensure_ascii=False, indent=1) + "\n"
)
PY
