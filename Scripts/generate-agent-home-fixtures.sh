#!/usr/bin/env bash
# Record what Bob says while the File under card gives an `#agent` task a home
# and a name: each preview, each list of names, each refusal, and the writes.
# Replies are keyed by the draft that asked, so a test only finds one when the
# panel builds the same draft. The vault and its config are throwaways, and the
# config names no agent variables.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-agent-home-fixture.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT

python3 - "$bob_bin" "$scratch_root" "$repo_root/Tests/Fixtures/agent-home-replies.json" <<'PY'
import json
import os
import pathlib
import shutil
import subprocess
import sys

bob_bin, scratch, destination = sys.argv[1:]
root = pathlib.Path(scratch)
stable_root = "/tmp/bob-mac-capture-agent-home-fixture"
TASKS_PLUGIN = {
    "globalFilter": "#task",
    "statusSettings": {
        "coreStatuses": [
            {"symbol": " ", "name": "Ready", "type": "TODO"},
            {"symbol": "x", "name": "Done", "type": "DONE"},
        ],
        "customStatuses": [
            {"symbol": "*", "name": "Next", "type": "TODO"},
            {"symbol": "/", "name": "In Progress", "type": "IN_PROGRESS"},
            {"symbol": "?", "name": "Blocked", "type": "TODO"},
            {"symbol": "-", "name": "Cancelled", "type": "CANCELLED"},
        ],
    },
}


def note(kind, parent=None, extra="", tasks=""):
    head = f'---\ntype: "[[{kind}]]"\n'
    if parent:
        head += f'parent: "[[{parent}]]"\n'
    return head + extra + "---\n## Tasks\n" + tasks


# Eleven links are planned, so one more is 12 of the 13 the config allows.
planned = "".join(f"\t- [[books#^read-{n}]]\n" for n in range(11))
NOTES = {
    ".obsidian/plugins/obsidian-tasks-plugin/data.json": json.dumps(TASKS_PLUGIN),
    "inbox.md": "# Inbox\n",
    "mac_inbox.md": note(
        "area", "inbox", tasks="- [ ] #task Sort the mail ^sort-mail\n"
    ),
    "books.md": note(
        "area",
        tasks="".join(f"- [ ] #task Read part {n} ^read-{n}\n" for n in range(11)),
    ),
    "dev.md": note("area"),
    "sase.md": note("project", "dev", "status: wip\n"),
    "sase_bob.md": note(
        "project",
        "sase",
        "status: wip\ntask_type: FIX\n",
        "- [ ] #task Fix the nightly sync ^fix-nightly-sync\n",
    ),
    "day.md": "## Pomodoros\n- [ ] () — READ\n" + planned + "- [ ] () — FIX\n",
}
CONFIG = (
    "agent:\n  name_env: []\nplan:\n  max_links: 13\n"
    "gaps:\n  track_empty: false\nthemes:\n  FIX: blue\n  READ: green\n"
)


def fresh_vault():
    for name in ["vault", "config", "state", "cache"]:
        shutil.rmtree(root / name, ignore_errors=True)
        (root / name).mkdir()
    for name, text in NOTES.items():
        path = root / "vault" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    (root / "config/bob.yml").write_text(CONFIG)


def bob(*args):
    env = {
        "PATH": os.environ["PATH"],
        "HOME": scratch,
        "XDG_CONFIG_HOME": f"{scratch}/config",
        "XDG_STATE_HOME": f"{scratch}/state",
        "XDG_CACHE_HOME": f"{scratch}/cache",
        "BOB_CONFIG_FILE": f"{scratch}/config/bob.yml",
        "BOB_DIR": f"{scratch}/vault",
        "BOB_DAY_FILE": f"{scratch}/vault/day.md",
        "BOB_NOW": "2026-12-27 09:30:00",
        "BOB_REF_JOBS_KICK": "off",
        "BOB_PRIORITY_ROLL_SEED": "fixture",
        "TZ": "UTC0",
    }
    done = subprocess.run([bob_bin, *args], env=env, capture_output=True, text=True)
    if not done.stdout.strip():
        raise SystemExit(f"{args}: exit {done.returncode}: {done.stderr}")
    return json.loads(done.stdout.replace(scratch, stable_root))


def capture(draft, *flags):
    return bob("capture", *flags, "--no-clip", "--format", "json", "--", draft)


replies = {"parse": {}, "complete": {}, "preview": {}, "write": {}, "named": {}}


def expect(reply, ok, what):
    if reply["ok"] is not ok:
        raise SystemExit(f"{what}: {json.dumps(reply, indent=2)}")
    return reply


def preview(draft, ok=True):
    """A draft that is on screen, or one the card only asks about."""
    replies["parse"][draft] = bob("capture-parse", "--format", "json", "--", draft)
    replies["preview"][draft] = expect(capture(draft, "--dry-run"), ok, draft)
    return replies["preview"][draft]


def names(draft, caret=None):
    caret = len(draft.encode()) if caret is None else caret
    reply = bob(
        "capture-complete", "--all-tasks", "--cursor", str(caret),
        "--format", "json", "--", draft,
    )
    replies["complete"][draft] = expect(reply, True, draft)
    return reply["block_id"]


def write(draft, *flags):
    fresh_vault()
    reply = expect(capture(draft, *flags), True, draft)
    fresh_vault()
    return reply


fresh_vault()
replies["named"]["targets"] = bob("capture-targets", "--format", "json")

# Both parts missing, with each home the tests visit.
task = "Fix the nightly sync %o:agent"
preview(task)
replies["write"][task] = expect(capture(task), False, task)
for home in ["sase_bob", "sase", "dev", "books"]:
    for name in names(f"{task} @{home}^")["suggestions"]:
        preview(f"{task} @{home}^{name}")
preview(f"{task} @sase_bob^mine")
preview(f"{task} @sase_bob^fix-nightly-sync", ok=False)
filed = f"{task} @sase_bob^fix-nightly-sync-2"
replies["write"][filed] = write(filed)

# Only the name is missing, then only the home.
preview(f"{task} @sase_bob")
mail = "@mac_inbox^mail-rules Write mail rules %o:agent"
preview(mail)
for home in ["sase_bob", "sase", "dev", "books"]:
    preview(mail.replace("mac_inbox", home))

# Two tasks beside one that is ready, asked about one at a time.
batch = "Plan the trip %o:agent\n\nPay the bill %o:agent @books^bill\n\nCall Ada %o:agent @dev"
preview(batch)
trip = batch.replace("agent\n", "agent @dev^plan-trip\n", 1)
names(batch.replace("agent\n", "agent @dev^\n", 1), len("Plan the trip %o:agent @dev^"))
preview(trip)
call = trip.replace("Ada %o:agent @dev", "Ada %o:agent @dev^call-ada")
preview(call)
replies["write"][call] = write(call)

# A list item leaves its list: Bob rewrites the whole draft around the answer.
listed = "@mac_inbox\n- Sweep the porch %o:agent\n- Buy milk"
need = preview(listed)["agent_handoff"]["needs"][0]["splice"]
moved = need["before"] + "dev^" + need["after"]
names(moved, len((need["before"] + "dev^").encode()))
preview(need["before"] + "dev^sweep-porch" + need["after"])

# Outcomes that add no link today.
preview("Ship it %s3 %o:agent @sase_bob^ship-it")
preview("@sase_bob+fix-nightly-sync %o:agent")

# Bob offers no edit for a template, so its refusal has to say what to type.
template = "Fix {0} @books %o:agent %t\n\nthis\nthat"
preview(template)
replies["write"][template] = expect(capture(template), False, template)

# A task that sits in an inbox moves out with the inbox card, never `keep`.
inbox = "@mac_inbox+sort-mail %o:agent"
preview(inbox)
named = replies["named"]
named["inbox-required"] = expect(
    capture(inbox, "--require-inbox-route-choice"), False, inbox
)
named["inbox-keep-refused"] = expect(
    capture(inbox, "--inbox-route", "1="), False, inbox
)
named["inbox-moved"] = write(inbox, "--inbox-route", "1=sase.md")
# The same refusal without the flag: only the inbox report says what to do.
named["inbox-home-required"] = expect(capture(inbox), False, inbox)

text = json.dumps(replies, ensure_ascii=False, indent=1, sort_keys=True)
pathlib.Path(destination).write_text(text + "\n")
print(f"wrote {destination}")
PY
