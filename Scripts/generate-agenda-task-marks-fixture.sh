#!/usr/bin/env bash
# Record Bob's agenda for a day whose tasks cover every task-mark state and
# agenda row kind: needs_you, failed, review, review_thin, missed task change,
# held, claimed, queued, running (with `then.at`), checking, manual bind
# without a machine, running on an unknown machine, armed for dispatch, armed
# with TODOs, armed on an unknown machine, off-clock, a subtask with marks,
# a long title with marks, a repeated link, a settled task, and a snoozed row.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-agenda-task-marks.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-agenda-task-marks"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config/bob" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin" "$vault/2026" "$vault/agents/2026"

cat > "$scratch_root/config/bob/config.yml" <<'YAML'
agents:
  writer: athena
  machines:
    - name: athena
      label: home server
      color: blue
    - name: apollo
      label: rendezvous server
      color: orange
    - name: hypnos
      hosts: [mac, kellys-mbp]
      label: MacBook
      color: green
YAML

cat > "$vault/.obsidian/plugins/obsidian-tasks-plugin/data.json" <<'JSON'
{
  "globalFilter": "#task",
  "statusSettings": {
    "coreStatuses": [
      {"symbol":" ","name":"Ready","type":"TODO"},
      {"symbol":"x","name":"Done","type":"DONE"}
    ],
    "customStatuses": [
      {"symbol":"*","name":"Next","type":"TODO"},
      {"symbol":"/","name":"In Progress","type":"IN_PROGRESS"},
      {"symbol":"?","name":"Blocked","type":"TODO"},
      {"symbol":"-","name":"Cancelled","type":"CANCELLED"}
    ]
  }
}
JSON

write_agent() {
  local stem="$1"
  shift
  cat > "$vault/agents/2026/${stem}.md" <<EOF
---
agent: "${stem}"
run: "run-7"
$*
---
EOF
}

write_agent "needs-you" $'origin: "dispatch"\nstate: "needs_you"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "apollo"\nreason: "launch"'
write_agent "failed" $'origin: "dispatch"\nstate: "failed"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "apollo"\nreason: "launch failed"'
write_agent "review" $'origin: "dispatch"\nstate: "review"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 2\ndispatch_host: "athena"'
write_agent "review-thin" $'origin: "dispatch"\nstate: "review_thin"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "hypnos"'
write_agent "missed" $'origin: "dispatch"\nstate: "review"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 1\ndispatch_host: "apollo"\ntask_changes_state: "missed"\ntask_changes_missed: 1'
write_agent "held" $'origin: "dispatch"\nstate: "held"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "athena"\nreason: "waiting for budget"'
write_agent "queued" $'origin: "dispatch"\nstate: "queued"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "athena"'
write_agent "fresh" $'origin: "dispatch"\nstate: "running"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "apollo"\nobserved_at: "2026-08-28T09:05:00-04:00"'
write_agent "checking" $'origin: "dispatch"\nstate: "running"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "apollo"\nobserved_at: "2026-08-28T08:40:00-04:00"'
write_agent "manual" $'origin: "bind"\nstate: "running"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0'
write_agent "mystery" $'origin: "dispatch"\nstate: "running"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "zeus"'
write_agent "accepted" $'origin: "dispatch"\nstate: "accepted"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 2\ndispatch_host: "apollo"'

cat > "$vault/tasks.md" <<'MD'
---
type: area
---

# Tasks

- [/] #task Answer the launch gate [[agents/2026/needs-you|🤖 needs-you]] ^needs-you
- [/] #task Retry failed migration [[agents/2026/failed|🤖 failed]] ^failed
- [/] #task Ship task marks in the panel [[agents/2026/review|🤖 review]] ^review
- [/] #task Check thin review [[agents/2026/review-thin|🤖 review-thin]] ^review-thin
- [/] #task Reconcile missed change [[agents/2026/missed|🤖 missed]] ^missed
- [/] #task Hold until quota resets [[agents/2026/held|🤖 held]] ^held
- [/] #task Queued overnight cleanup [[agents/2026/queued|🤖 queued]] ^queued
- [/] #task Watch live worker with a long title that wraps or truncates before the robot drops its machine tag [[agents/2026/fresh|🤖 fresh]] TODO: verify #off ^fresh
- [/] #task Probe stale heartbeat [[agents/2026/checking|🤖 checking]] ^checking
- [/] #task Manual bind without a configured machine [[agents/2026/manual|🤖 manual]] ^manual
- [/] #task Run on an unconfigured host [[agents/2026/mystery|🤖 mystery]] ^mystery
- [ ] #task TODO: prepare release notes #agent ^armed
  ```sase @apollo
  Go.
  ```
- [ ] #task Armed task with a long title that keeps its machine tag even when narrow #agent ^armed-long
  ```sase @hypnos
  Go.
  ```
- [?] #task Armed on an unknown host #agent ^armed-unknown
  ```sase @zeus
  Go.
  ```
- [ ] #task Outer off-clock task #off ^outer
  - [/] #task Inner subtask with review agent [[agents/2026/review|🤖 review]] TODO: check
- [/] #task Settled agent stays clean [[agents/2026/accepted|🤖 accepted]] ^settled
- [*] #task Later snoozed task [[agents/2026/fresh|🤖 fresh]] TODO: follow up ^later
MD

cat > "$vault/2026/20260828.md" <<'MD'
# 2026-08-28

## Pomodoros

- [ ] (0900-0930) — FIX
  - [[tasks#^needs-you]]
  - [[tasks#^failed]]
  - [[tasks#^review]]
  - [[tasks#^review-thin]]
  - [[tasks#^missed]]
  - [[tasks#^held]]
  - [[tasks#^queued]]
  - [[tasks#^fresh]]
  - [[tasks#^checking]]
  - [[tasks#^manual]]
  - [[tasks#^mystery]]
  - [[tasks#^armed]]
  - [[tasks#^armed-long]]
  - [[tasks#^armed-unknown]]
  - [[tasks#^outer]]
  - [[tasks#^settled]]
- [ ] () — OPS
  - [[tasks#^fresh]]

## Snoozed

- **1530** [[tasks#^later]]
MD

env -i \
  PATH="$PATH" \
  HOME="$scratch_root" \
  XDG_CONFIG_HOME="$scratch_root/config" \
  XDG_STATE_HOME="$scratch_root/state" \
  XDG_CACHE_HOME="$scratch_root/cache" \
  BOB_DIR="$vault" \
  BOB_DAY_FILE="$vault/2026/20260828.md" \
  BOB_NOW="2026-08-28 09:10:00" \
  BOB_REF_JOBS_KICK=off \
  TZ="America/New_York" \
  "$bob_bin" capture-pomodoros --tasks --format json > "$scratch_root/out.json"

python3 - "$scratch_root" "$stable_root" "$repo_root/Tests/Fixtures/agenda-task-marks.json" <<'PY'
import json
import pathlib
import sys

scratch_root, stable_root, destination = sys.argv[1:]
text = pathlib.Path(scratch_root, "out.json").read_text().replace(scratch_root, stable_root)
pathlib.Path(destination).write_text(
    json.dumps(json.loads(text), indent=2, ensure_ascii=False) + "\n"
)
PY

echo "wrote agenda-task-marks.json"
