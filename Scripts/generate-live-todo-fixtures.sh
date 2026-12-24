#!/usr/bin/env bash
# Record what Bob says about the TODOs of a draft while it is typed: for each
# draft, its parse (`live-todo-<name>-parse.json`) and the preview of the same
# text (`live-todo-<name>-preview.json`). Between them they cover a new armed
# task, an edit of an existing task, a new project's own line, a recipe, a long
# title beside a folded run, a closed task, and a pasted clip.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-live-todo-fixture.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-live-todo-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin"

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
{
  cat <<'MD'
---
type: area
---

# Fleet

- [/] #task Set up the new machines ^machines
  - [ ] TODO(bryan): pick a host name
  - [ ] Copy the keys over
  - Ask `ssh` about it, TODO: check [[apollo|the apollo notes]] for #infra
  - [x] #task Order the cables
    - TODO: compare prices
- [*] #task Move every backup job off the old disk before it fills up again, then TODO: decide who watches the nightly runs while the new disk settles in #agent ^backups
MD
  # Enough notes that the panel folds them.
  for disk in {1..24}; do
    echo "  - Disk $disk is still in use"
  done
  cat <<'MD'
  - TODO
- [x] #task Retire the old router, TODO: recycle it ^router
MD
} > "$vault/fleet.md"
printf -- '---\ntype: ref\n---\n\n# Host\n' > "$vault/host.md"
printf 'TODO: read this first\nthen this' > "$scratch_root/clip.txt"
printf '## Pomodoros\n\n- [ ] Current (0900-0930)\n' > "$vault/day.md"

bob() {
  env -i \
    PATH="$PATH" \
    HOME="$scratch_root" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_DIR="$vault" \
    BOB_DAY_FILE="$vault/day.md" \
    BOB_NOW="2026-12-24 09:30:00" \
    BOB_REF_JOBS_KICK=off \
    BOB_CLIPBOARD_CMD="cat $scratch_root/clip.txt" \
    TZ="UTC0" \
    "$bob_bin" "$@"
}

store() {
  python3 - "$scratch_root" "$stable_root" "$fixtures/$1.json" <<'PY'
import json
import pathlib
import sys

scratch_root, stable_root, destination = sys.argv[1:]
text = pathlib.Path(scratch_root, "out.json").read_text().replace(scratch_root, stable_root)
pathlib.Path(destination).write_text(
    json.dumps(json.loads(text), indent=2, ensure_ascii=False) + "\n")
PY
}

# record NAME DRAFT: store one draft's parse and its preview.
record() {
  local name="$1" draft="$2"
  bob capture-parse --format json -- "$draft" > "$scratch_root/out.json"
  store "live-todo-$name-parse"
  bob capture --dry-run --format json -- "$draft" > "$scratch_root/out.json"
  store "live-todo-$name-preview"
}

record task $'Ship 🚀 TODO: pick [[host]] %o:agent\n- [ ] TODO'
record note $'@fleet+machines TODO: label the _new_ ports'
record long $'@fleet+backups Label the drive, TODO: ask **zoë** first'
record closed $'@fleet+router Cables too, TODO: find the adapter'
record project $'@fleet^garage@ Clear the garage, TODO: book a van'
record recipe $'Write the release notes %sase: TODO: say which release #plan'
record clip $'Read the paste\n- [ ] TODO: sort it %c'

echo "wrote live-todo-*.json"
