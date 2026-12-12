#!/usr/bin/env bash
# Generate truthful wikilink-task parse fixtures, plus the open-first and
# completed `((` candidate lists, from this checkout's built Bob. Uses an
# isolated vault and the same BOB_BIN convention as sibling generators.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi
scratch_root="$(mktemp -d /tmp/bob-wikilink-task-parse-vault.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
mkdir -p "$scratch_root/.obsidian"

parse() {
  local draft="$1"; local out="$2"
  BOB_DIR="$scratch_root" "$bob_bin" capture-parse --format json -- "$draft" \
    > "$repo_root/Tests/Fixtures/$out"
}

parse 'Follow up ((' capture-parse-wikilink-task-open.json
parse 'Follow up ((s' capture-parse-wikilink-task-query.json
parse 'Follow up [[mac_inbox#^inbox-plain]]' capture-parse-wikilink-task-inserted.json

# The additive spans did not exist in older Bob builds. Derive the exact old
# response shape from the generated parse fixture by removing only these new
# span kinds; all other parser output stays the current source's real output.
python3 - \
  "$repo_root/Tests/Fixtures/capture-parse-wikilink-task-open.json" \
  "$repo_root/Tests/Fixtures/capture-parse-wikilink-task-old-bob.json" <<'PY'
import json
import pathlib
import sys

source, destination = map(pathlib.Path, sys.argv[1:])
data = json.loads(source.read_text())
data["spans"] = [
    span
    for span in data.get("spans", [])
    if not span.get("kind", "").startswith("wikilink_task_")
]
destination.write_text(json.dumps(data, indent=2) + "\n")
PY

# The vault behind wikilink-task-complete-full.json, plus dated history: the
# open-first list the `((` picker opens with, and the `--closed-tasks` list
# Command-X shows. Close dates sit in 2020 so the app always renders the year.
cat > "$scratch_root/mac_inbox.md" <<'MD'
- [ ] #task Inbox chore ^inbox-chore
- [ ] #task Inbox plain
- [ ] #task Inbox hidden #hide ^inbox-hidden
MD
cat > "$scratch_root/home.md" <<'MD'
# Home
- [ ] #task Buy milk ^milk
- [/] #task Cook dinner ^dinner
- [ ] #task No id yet
- [x] #task Done deed ^done-deed
- [-] #task Cancelled chore ^cancelled-chore
- [x] #task Clean the oven [completion:: 2020-10-18]
MD
cat > "$scratch_root/cash.md" <<'MD'
- [ ] #task Confirm grocery budget ^budget
- [*] #task Plan meals ^meals
MD
cat > "$scratch_root/sase_cleanup.md" <<'MD'
- [/] #task Stop idling when no agents run ^no-idle
- [ ] #task Fix deep bug ^deep-fix
- [x] #task Stop the idle footprint leak [completion:: 2020-10-31] ^footprint-leak
- [-] #task Measure the footprint twice [cancelled:: 2020-10-29] ^footprint-twice
MD
mkdir -p "$scratch_root/done"
cat > "$scratch_root/done/sase_old.md" <<'MD'
- [x] #task Report footprint per machine [completion:: 2020-10-20] ^footprint-report
- [x] #task Retire the footprint script [completion:: 2020-10-19]
MD

complete() {
  local flag="$1"; local out="$2"
  BOB_DIR="$scratch_root" BOB_NOW="2026-09-30 09:02:00" "$bob_bin" capture-complete \
    --all-tasks "$flag" --cursor 12 --format json -- 'Follow up ((' \
    > "$repo_root/Tests/Fixtures/$out"
}

complete --open-first wikilink-task-complete-open-first.json
complete --closed-tasks wikilink-task-complete-closed.json

echo "Generated wikilink-task fixtures with $("$bob_bin" --version | head -n 1)"
