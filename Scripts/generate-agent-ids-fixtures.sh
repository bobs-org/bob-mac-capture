#!/usr/bin/env bash
# Record how Bob names each task's agents: one reply for every task picker, the
# scoped Go To rows, the Move card, and the Pull-In rows. The vault and its
# config are throwaways. The long title is 250 characters before its agent
# link, as in the capture that could not find `sase-281`.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-agent-ids-fixture.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT

python3 - "$bob_bin" "$scratch_root" "$repo_root/Tests/Fixtures/agent-ids-replies.json" <<'PY'
import json
import os
import pathlib
import subprocess
import sys

bob_bin, scratch, destination = sys.argv[1:]
root = pathlib.Path(scratch)
vault = root / "vault"
stable_root = "/tmp/bob-mac-capture-agent-ids-fixture"
day = "2026/20260710.md"
long = ("Keep every word of a task title that runs past the old limit " * 5)[:249] + "."
link = "[[agents/2026/k3|🤖 sase-281]]"
NOTES = {
    ".obsidian/plugins/obsidian-tasks-plugin/data.json": json.dumps(
        {
            "globalFilter": "#task",
            "statusSettings": {
                "coreStatuses": [
                    {"symbol": " ", "name": "Ready", "type": "TODO"},
                    {"symbol": "x", "name": "Done", "type": "DONE"},
                    {"symbol": "/", "name": "In Progress", "type": "IN_PROGRESS"},
                ],
                "customStatuses": [
                    {"symbol": "?", "name": "Blocked", "type": "ON_HOLD"}
                ],
            },
        }
    ),
    "sase.md": f"""---
type: "[[area]]"
---
# Tasks

- [ ] #task sase-281 decoy ^decoy
- [/] #task sase-281 active decoy ^adecoy
- [x] #task sase-281 closed decoy [completion:: 2026-07-02] ^cdecoy
- [ ] #task {long} {link} [id:: sase__cap] ^cap
- [/] #task Active {long} {link} ^act
- [ ] #task Child work [[agents/2026/sase-281.1|🤖 sase-281.1]] ^child
- [ ] #task Logged run [[agents/2026/m9|🤖 m9]] ^logged
- [ ] #task Second prerequisite [id:: sase__second] ^second
- [?] #task Next step {link} [dependsOn:: sase__cap] ^next
- [?] #task Held step {link} [dependsOn:: sase__cap, sase__second] ^held
- [x] #task Closed step {link} [completion:: 2026-07-01] ^closed
- [ ] #task Missing name {link}
""",
    "done/sase_done.md": "- [x] #task Archived step [completion:: 2026-07-01] ^old\n",
    # The decoy is on Today, which leads `!` for ordinary matches.
    day: "## Pomodoros\n\n- [ ] (**1200-1230**) Work\n  - [[sase#^decoy]]\n",
    "agents/2026/k3.md": "---\nagent: k3\nbead: sase-281\nfor_bead: sase-7\n---\n",
    "agents/2026/m9.md": "---\nagent: m9\n---\n",
    "agents/2026/sase-281.1.md": "---\nagent: sase-281.1\nbead: sase-281.1\n---\n",
    "agents/2026/sase-150.md": '---\nagent: sase-150\ntask: "[[sase#^logged]]"\n---\n',
    "agents/2026/sase-160.md": '---\nagent: sase-160\ntask: "[[sase_done#^old]]"\n---\n',
}
for name, text in NOTES.items():
    path = vault / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
(root / "config.yml").write_text("")
env = {
    "PATH": os.environ["PATH"],
    "HOME": str(root),
    "TZ": "UTC0",
    "BOB_DIR": str(vault),
    "BOB_DAY_FILE": str(vault / day),
    "BOB_NOW": "2026-07-10 12:05:00",
    "BOB_CONFIG_FILE": str(root / "config.yml"),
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


def dry_run(draft):
    return bob("capture", "--dry-run", "-f", "json", "--", draft)


replies = {
    "active_task": complete("^"),
    "task_link": complete(":"),
    "task_goto": complete("", "-g", "tasks"),
    "task_goto_closed": complete("", "-g", "tasks", "-C"),
    "dependency": complete("&"),
    "dependency_draft": complete("@sase\n- sase-281 in the draft ^drafted\n- Other &", "-D"),
    "blocked_task": complete("Create a report *"),
    "links_to": complete("~"),
    "links_to_closed": complete("~", "-C"),
    "linked_from": complete("~~"),
    "task_complete": complete("!"),
    "wikilink": complete("((", "-O"),
    "wikilink_closed": complete("((", "-C"),
    "wikilink_draft": complete("@sase\n- sase-281 in the draft ^drafted\n- Other ((", "-O", "-D"),
    "block_id_link": complete("@sase:"),
    "block_id_goto": complete("@sase^"),
    "parent_task": complete("+"),
    "parent_task_note": complete("@sase+"),
    "project_task_move": complete("Make packet @sase^new@\n- ^"),
    "move_choice": {"move_choice": dry_run("Make packet @sase^new@\n- ^^")["move_choice"]},
    "close": {"task_complete": dry_run("!sase:cap")["task_complete"]},
}
for name, reply in replies.items():
    assert '"agent_ids"' in json.dumps(reply), name
pathlib.Path(destination).write_text(
    json.dumps(replies, ensure_ascii=False, indent=1) + "\n"
)
PY
