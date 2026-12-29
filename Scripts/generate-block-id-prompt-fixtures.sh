#!/usr/bin/env bash
# Generate truthful fixtures for the block ID prompt from a landed Bob: what
# `bob` answers right after `@note^`, `@note:`, or a bullet's ` ^` or ` :`,
# including nested rows, and what it answers where the placeholder starts. Follows
# Scripts/generate-relation-describe-fixtures.sh conventions: isolated vault,
# explicit BOB_BIN (never PATH bob), documented inputs.
#
# Inputs (scratch vault only): `file.md`, a task destination, and `tasks.md`
# with one task to relate to.
#
# `block-id-prompt-parse-<stem>.json` reads one draft, and
# `block-id-prompt-complete-<stem>-<cursor>.json` completes it at that byte. The
# first cursor of each pair is the caret, the second the placeholder's start.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-block-id-prompt-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-block-id-prompt-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin"
: > "$scratch_root/config.yml"
cat > "$vault/.obsidian/plugins/obsidian-tasks-plugin/data.json" <<'JSON'
{"globalFilter":"#task","statusSettings":{"coreStatuses":[{"symbol":" ","name":"Todo","type":"TODO"},{"symbol":"x","name":"Done","type":"DONE"}],"customStatuses":[{"symbol":"-","name":"Cancelled","type":"CANCELLED"}]}}
JSON
echo '# Inbox' > "$vault/mac_inbox.md"
cat > "$vault/file.md" <<'MD'
---
type: "[[area]]"
---
# File

## Tasks

- [ ] #task Sort the papers ^sort-papers
MD
cat > "$vault/tasks.md" <<'MD'
---
type: "[[area]]"
---
# Tasks

## Tasks

- [ ] #task Target ^target
MD

run_bob() {
  env -u SASE_AGENT_NAME -u AI_AGENT \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_CONFIG_FILE="$scratch_root/config.yml" \
    BOB_DIR="$vault" \
    BOB_NOW="2026-12-24 09:00:00" \
    TZ=UTC0 \
    "$bob_bin" "$@"
}

# persist NAME: keep Bob's answer, with the scratch path made stable
persist() {
  python3 - "$scratch_root/raw.json" "$fixtures/block-id-prompt-$1.json" \
    "$scratch_root" "$stable_root" <<'PY'
import json
import pathlib
import sys

source, destination, scratch_root, stable_root = sys.argv[1:]
raw = pathlib.Path(source).read_text()
for prefix in ("/private" + scratch_root, scratch_root):
    raw = raw.replace(prefix, stable_root)
if json.loads(raw).get("ok") is not True:
    sys.exit(f"unexpected answer for {destination}: {raw}")
pathlib.Path(destination).write_text(raw)
PY
}

bytes() {
  printf '%s' "$1" | wc -c | tr -d ' '
}

parse() {
  run_bob capture-parse --format json -- "${2/‸/}" > "$scratch_root/raw.json"
  persist "parse-$1"
}

# complete STEM MARKED [START] [OPTION...]: `‸` is the caret, else the end of the
# draft. An empty START asks at the caret only. The options are those the app
# sends for the caret's spans and needs.
complete() {
  local stem="$1" draft="${2/‸/}" cursor
  local cursors=("$(bytes "${2%%‸*}")" ${3:+"$3"})
  shift 3
  for cursor in "${cursors[@]}"; do
    run_bob capture-complete --all-tasks "$@" --cursor "$cursor" --format json -- "$draft" \
      > "$scratch_root/raw.json"
    persist "complete-$stem-$cursor"
  done
}

related=(--open-first --draft-candidates)

# The note name is typed and the separator is next.
parse note 'Answer the gate! @file'
complete note 'Answer the gate! @file' ''
parse note-related 'Answer the gate! @file ~tasks:target'
complete note-related 'Answer the gate! @file‸ ~tasks:target' ''

parse caret 'Answer the gate! @file^'
complete caret 'Answer the gate! @file^' 22
parse caret-related 'Answer the gate! @file^ ~tasks:target'
complete caret-related 'Answer the gate! @file^‸ ~tasks:target' 22 "${related[@]}"
parse colon-related 'Answer the gate! @file: ~tasks:target'
complete colon-related 'Answer the gate! @file:‸ ~tasks:target' 22 "${related[@]}"

# In front of a tag and an inline recipe, and the states just before typing `:`
# and `~` there. The recipe must neither hide a menu nor join an edit.
recipe='%o:agent %sase: Sort it. #research'
parse recipe-note "Answer the gate! @file $recipe"
complete recipe-note "Answer the gate! @file‸ $recipe" ''
parse recipe-colon "Answer the gate! @file: $recipe"
complete recipe-colon "Answer the gate! @file:‸ $recipe" 22
parse recipe-gap "Answer the gate! @file  $recipe"
complete recipe-gap "Answer the gate! @file ‸ $recipe" ''
parse recipe-tilde "Answer the gate! @file ~ $recipe"
complete recipe-tilde "Answer the gate! @file ~‸ $recipe" 23 "${related[@]}"
parse recipe-relating "Answer the gate! @file ~ta $recipe"
complete recipe-relating "Answer the gate! @file ~ta‸ $recipe" 23 "${related[@]}"

# Beside a relation, or below an item, that is still being picked.
parse caret-relating 'Answer the gate! @file^ ~ta'
complete caret-relating 'Answer the gate! @file^‸ ~ta' 22 "${related[@]}"
complete caret-relating 'Answer the gate! @file^ ~ta' 24 "${related[@]}"
parse below-parent $'First +ta\n\nAnswer the gate! @file^'
complete below-parent $'First +ta\n\nAnswer the gate! @file^' 33
parse below-name $'@tasks:target#\n\nAnswer the gate! @file^'
complete below-name $'@tasks:target#\n\nAnswer the gate! @file^' 38

# A task ID on a project note's bullet.
parse bullet $'Do it @file^trip@\n- hi ^'
complete bullet $'Do it @file^trip@\n- hi ^' 23

# Grammar 65: `^` names the row under the caret. A nested `:` still
# plans the task. Record the answers the panel asks for after typing.
nested() {
  parse "nested-$1" "$2"
  complete "nested-$1" "$2" ''
}
nested inbox $'Ship import\n- Why ^'
nested task $'Ship import @file\n- [ ] Accept an empty file ^'
nested named $'Ship import @file^ship\n- [ ] Empty file ^empty\n  - Why ^'
nested list $'@file\n- Ship import ^ship\n  - [ ] Accept an empty file ^‸\n  - Why ^why\n- Write docs ^docs'
nested existing $'More context @file+sort-papers\n- Why ^'
nested project $'Take a trip @file^trip@\n- Book train ^train\n  - [ ] Check tickets ^'
nested colon $'@file\n- Ship import\n  - Why :'

# Pickers that do want the whole pool from the placeholder's start.
parse merge-in 'Buy milk < +ta'
complete merge-in 'Buy milk < +ta' 11
parse link ':ta'
complete link ':ta' 0

# `;` types the `:` in front of the relation.
run_bob capture-rewrite --cursor 23 --format json -- 'Answer the gate! @file; ~tasks:target' \
  > "$scratch_root/raw.json"
persist rewrite

echo "Generated block-id-prompt fixtures with $(run_bob --version | head -n 1)"
