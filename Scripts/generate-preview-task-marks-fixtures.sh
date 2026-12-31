#!/usr/bin/env bash
# Record real `bob capture --dry-run -f json` preview fixtures covering task
# marks across close cards (including two+ active agents like bob-cli-1ax),
# Pomodoro blocks (`before` event time + ◐, `after` agent + TODO + off-clock,
# `🍅`, strikes, trailing ` #`, and offered unblocked badges), start cards,
# complete cards, toggle/link cards, task blocks, new preview rows, project
# note links/moves, and `task_line` fallback.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-preview-task-marks.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-preview-task-marks"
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

write_agent "bob-cli-1ax" $'origin: "dispatch"\nstate: "running"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "apollo"\nobserved_at: "2026-08-28T09:05:00-04:00"'
write_agent "bob-cli-review" $'origin: "dispatch"\nstate: "review"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 2\ndispatch_host: "athena"'
write_agent "bob-cli-needs" $'origin: "dispatch"\nstate: "needs_you"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "apollo"\nreason: "launch"'
write_agent "bob-cli-failed" $'origin: "dispatch"\nstate: "failed"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "apollo"\nreason: "build failed"'
write_agent "bob-cli-thin" $'origin: "dispatch"\nstate: "review_thin"\nstate_since: "2026-08-28T08:31:00-04:00"\nevidence: 0\ndispatch_host: "hypnos"'

cat > "$vault/bob.md" <<'MD'
---
type: "[[area]]"
---

# Bob

## Tasks

- [/] #task Start showing little robot heads in the capture panel [[agents/2026/bob-cli-1ax|🤖 bob-cli-1ax]] ^robot-heads
- [/] #task Integrate area/prj/sub-prj/leaf-prj concept for sase repos [[agents/2026/bob-cli-review|🤖 bob-cli-review]] ^area-prj
- [/] #task Fix launch gate before closing [[agents/2026/bob-cli-needs|🤖 bob-cli-needs]] [id:: launch-gate] ^launch-gate
- [?] #task Follow up after launch gate [[agents/2026/bob-cli-thin|🤖 bob-cli-thin]] [dependsOn:: launch-gate] ^after-gate
- [?] #task Still waiting on another prereq [[agents/2026/bob-cli-failed|🤖 bob-cli-failed]] [dependsOn:: launch-gate,other-blocker] ^still-waiting
- [ ] #task Other blocker [id:: other-blocker] ^other-blocker
- [*] #task Prepare release notes #agent ^armed-release
  - TODO: verify changelog
  - TODO: check release train
  ```sase @hypnos
  Go.
  ```
- [*] #task Take a quick walk #off ^quick-walk
- [ ] #task Toggle target with running agent [[agents/2026/bob-cli-1ax|🤖 bob-cli-1ax]] TODO: check ^toggle-me
- [ ] #task Link target with review agent [[agents/2026/bob-cli-review|🤖 bob-cli-review]] ^link-me
- [/] #task Complete parent with subtasks [[agents/2026/bob-cli-review|🤖 bob-cli-review]] [id:: complete-parent] ^complete-parent
  - ![[bob#^closed-child]]
  - ![[bob#^left-open-child]]
- [/] #task Closed child with agent [[agents/2026/bob-cli-1ax|🤖 bob-cli-1ax]] ^closed-child
- [?] #task Left open child with failed agent [[agents/2026/bob-cli-failed|🤖 bob-cli-failed]] [dependsOn:: other-blocker] ^left-open-child
- [?] #task Unblocked dependent of parent [[agents/2026/bob-cli-thin|🤖 bob-cli-thin]] [dependsOn:: complete-parent] ^unblocked-dep
- [?] #task Still blocked after parent [[agents/2026/bob-cli-failed|🤖 bob-cli-failed]] [dependsOn:: complete-parent,other-blocker] ^still-blocked-dep
- [ ] #task Move candidate task [[agents/2026/bob-cli-review|🤖 bob-cli-review]] ^move-me
- [ ] #task ID-less note pull task [[agents/2026/bob-cli-1ax|🤖 bob-cli-1ax]]
MD

cat > "$vault/2026/20260828.md" <<'MD'
# 2026-08-28

## Events

- [ ] #task **0930-1000** — Design sync #off ^design-sync

## Pomodoros

- [ ] (**0900-0930**) — BUILD
  - 🍅 [[bob#^robot-heads]]
  - 🍅 [[bob#^area-prj]]
  - [[bob#^launch-gate]]
  - [[bob#^armed-release]] #
  - [[bob#^quick-walk]]
  - [[#^design-sync]]
- [ ] () — FIX
  - [[bob#^armed-release]]
  - [[bob#^area-prj]]
  - [[bob#^robot-heads]]
MD

run_capture() {
  local dest="$1"
  local draft="$2"
  env -i \
    PATH="$PATH" \
    HOME="$scratch_root" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_DIR="$vault" \
    BOB_DAY_FILE="$vault/2026/20260828.md" \
    BOB_NOW="2026-08-28 09:10:00" \
    BOB_PRIORITY_ROLL_SEED="preview-task-marks" \
    BOB_REF_JOBS_KICK=off \
    TZ="America/New_York" \
    "$bob_bin" capture --dry-run --no-clip --format json -- "$draft" > "$scratch_root/out.json"

  python3 - "$scratch_root" "$stable_root" "$repo_root/Tests/Fixtures/$dest" <<'PY'
import json
import pathlib
import sys

scratch_root, stable_root, destination = sys.argv[1:]
text = pathlib.Path(scratch_root, "out.json").read_text().replace(scratch_root, stable_root)
pathlib.Path(destination).write_text(
    json.dumps(json.loads(text), indent=2, ensure_ascii=False) + "\n"
)
PY
  echo "wrote $dest"
}

run_capture "preview-marks-close.json" "x!3"
run_capture "preview-marks-start.json" "=fix~2"
run_capture "preview-marks-complete.json" "!bob:complete-parent"
run_capture "preview-marks-toggle-link.json" $'@bob+toggle-me!\n\n@bob:link-me#fix\n\nShip armed agent task @bob :ship-armed #agent\n- TODO: add tests\n\nNote on running task @bob+robot-heads'
run_capture "preview-marks-project-note.json" $'TODO: launch project [[agents/2026/bob-cli-1ax|🤖 bob-cli-1ax]] @bob^launch-prj@\n- TODO: new step [[agents/2026/bob-cli-review|🤖 bob-cli-review]] :step\n- ^move-me'
run_capture "preview-marks-note-pull.json" "@bob"
