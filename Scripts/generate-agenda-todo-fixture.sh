#!/usr/bin/env bash
# Record Bob's agenda for a day whose tasks have TODOs in every place the panel
# paints them: a title, a requirement, a note, a recipe, a closed nested task,
# an armed task, a repeated link, a closed task, and a snoozed row.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-agenda-todo-fixture.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-agenda-todo-fixture"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin" "$vault/2026"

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
cat > "$vault/fleet.md" <<'MD'
---
type: area
---

# Fleet

- [/] #task Set up the new machines ^machines
  - [ ] TODO(bryan): pick a host name [created_at:: 2026-12-22T09:15]
  - [ ] Copy the keys over
  - *2026-12-23 17:12* — TODO: athena + apollo configured
  - Ask `ssh` about TODO, TODO: check [[apollo|the apollo notes]] for #infra
  - [x] #task Order the cables [completion:: 2026-12-22]
    - TODO: compare prices
- [*] #task TODO: write the release notes #agent [created:: 2026-12-22] ^notes
  ```sase
  TODO: say which release
  ```
- [*] #task Move every backup job off the old disk before it fills up again, then TODO: decide who watches the nightly runs while the new disk settles in ^backups
  - TODO
- [x] #task Retire the old router, TODO: recycle it [completion:: 2026-12-23] ^router
- [*] #task TODO: call the electrician ^electrician
MD
cat > "$vault/2026/20261223.md" <<'MD'
# 2026-12-23

## Pomodoros

- [ ] (1700-1730) — FIX
  - TODO: a session note belongs to no task
  - [[fleet#^machines]]
  - [[fleet#^notes]]
  - [[fleet#^router]]
- [ ] () — OPS
  - [[fleet#^backups]]
  - [[fleet#^machines]]

## Snoozed

- **1930** [[fleet#^electrician]]
MD

env -i \
  PATH="$PATH" \
  HOME="$scratch_root" \
  XDG_CONFIG_HOME="$scratch_root/config" \
  XDG_STATE_HOME="$scratch_root/state" \
  XDG_CACHE_HOME="$scratch_root/cache" \
  BOB_DIR="$vault" \
  BOB_DAY_FILE="$vault/2026/20261223.md" \
  BOB_NOW="2026-12-23 17:15:00" \
  BOB_REF_JOBS_KICK=off \
  TZ="UTC0" \
  "$bob_bin" capture-pomodoros --tasks --format json > "$scratch_root/out.json"

python3 - "$scratch_root" "$stable_root" "$repo_root/Tests/Fixtures/agenda-todos.json" <<'PY'
import json
import pathlib
import sys

scratch_root, stable_root, destination = sys.argv[1:]
text = pathlib.Path(scratch_root, "out.json").read_text().replace(scratch_root, stable_root)
pathlib.Path(destination).write_text(
    json.dumps(json.loads(text), indent=2, ensure_ascii=False) + "\n")
PY

echo "wrote agenda-todos.json"
