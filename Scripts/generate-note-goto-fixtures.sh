#!/usr/bin/env bash
# Generate truthful Go To Notes fixtures from the bob-cli implementation.
# Inputs are written only to an isolated synthetic vault; never use PATH bob.
#
# Synthetic vault inputs:
#   2026/20261114.md (BOB_NOW=2026-11-14 09:00:00)
#   mac_inbox.md with one open #task fixture task
#   Areas/cash.md (area, color green, alias money)
#   Other/money.md (plain note)
#   Views/Monthly.base (Base view; included in Bob's catalog)
#   done/a_done.md (archive, parent: [[cash]])
#   ref_history/blogs/old.md (archive)
#   2026/20261114_{habit,done,poms,events}.md (satellites)
#
# Outputs are the three `capture-complete --goto` pools the Control-F card
# fetches: open tasks, the living notes (note-goto.json), and the archived
# notes. Each request sends an empty query, as the app does. Output paths use a
# stable synthetic root after generation.
#
# The note-goto-old-bob-* and goto-old-bob-stderr.txt fixtures record Bobs that
# predate `--goto`, so this script does not write them.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (for example bob-cli/target/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-note-goto-fixtures.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-note-goto-fixture-vault"
vault="$scratch_root/vault"
cache="$scratch_root/cache"
config="$scratch_root/config.yml"
fixtures="$repo_root/Tests/Fixtures"
mkdir -p "$vault/2026" "$vault/Areas" "$vault/Other" "$vault/Views" \
  "$vault/done" "$vault/ref_history/blogs" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin" "$cache"

cat > "$config" <<'YAML'
plan:
  max_ready_per_note: 5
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
      {"symbol":"*","name":"Next","type":"ON_HOLD"},
      {"symbol":"/","name":"In Progress","type":"IN_PROGRESS"}
    ]
  }
}
JSON

cat > "$vault/2026/20261114.md" <<'MD'
---
type: "[[day]]"
---
# Saturday
MD

cat > "$vault/mac_inbox.md" <<'MD'
---
type: "[[area]]"
---
# Mac inbox

## Tasks
- [ ] #task Fixture task ^fixture-task
MD

cat > "$vault/Areas/cash.md" <<'MD'
---
type: "[[area]]"
title: cash
aliases: [money]
color: green
---
# Cash
MD

cat > "$vault/Other/money.md" <<'MD'
---
title: Money plan
aliases: [budget]
---
# Money plan
MD

cat > "$vault/Views/Monthly.base" <<'JSON'
{"views":[{"name":"Monthly"}]}
JSON

cat > "$vault/done/a_done.md" <<'MD'
---
title: A
parent: "[[cash]]"
---
# A
MD

cat > "$vault/ref_history/blogs/old.md" <<'MD'
---
title: Old blog
---
# Old blog
MD

for suffix in habit done poms events; do
  cat > "$vault/2026/20261114_${suffix}.md" <<MD
---
type: "[[day]]"
---
# Saturday ${suffix}
MD
done

export BOB_DIR="$vault"
export BOB_CONFIG_FILE="$config"
export BOB_DAY_FILE="$vault/2026/20261114.md"
export BOB_NOW="2026-11-14 09:00:00"
export XDG_CACHE_HOME="$cache"

persist() {
  python3 - "$1" "$fixtures/$2" "$scratch_root" "$stable_root" <<'PY'
import json
import pathlib
import sys

source, destination, scratch_root, stable_root = sys.argv[1:]
raw = pathlib.Path(source).read_text()
for prefix in ("/private" + scratch_root, scratch_root):
    raw = raw.replace(prefix, stable_root)
json.loads(raw)
pathlib.Path(destination).write_text(raw)
PY
}

goto_pool() {
  local scope="$1" out="$2"
  shift 2
  "$bob_bin" capture-complete -b "$vault" --all-tasks --goto "$scope" "$@" \
    --cursor 0 --format json -- "" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
}

assert_json() {
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$fixtures/$1"
}

goto_pool tasks note-goto-complete-tasks.json
goto_pool notes note-goto.json
goto_pool notes note-goto-archive.json --archived-notes

for fixture in \
  note-goto-complete-tasks.json \
  note-goto.json \
  note-goto-archive.json
do
  assert_json "$fixture"
done
