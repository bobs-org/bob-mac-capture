#!/usr/bin/env bash
# Generate truthful relation-label description fixtures from a landed Bob:
# label meanings on rows, the naming question's typed rows, `bob relations
# describe`, and a draft that types an undescribed label. Follows
# Scripts/generate-draft-dependency-fixtures.sh conventions: isolated vault,
# explicit BOB_BIN (never PATH bob), documented inputs.
#
# Inputs (scratch vault only): `tasks.md` with one target task and links whose
# labels are described, in use without a sentence (`see`), and hidden with
# (`polishes`) and without (`chat about`) one. `duplicate of` and `superseded
# by` cancel, the second also moves dependents, and `implemented by` completes.
#
# `relation-describe-*-described.json` answers the same draft after `bob
# relations describe` saved `builds on`.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-relation-describe-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-relation-describe-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin"
cat > "$scratch_root/config.yml" <<'YAML'
relations:
  cancel_labels:
    - duplicate of
    - label: superseded by
      dependents: move
  complete_labels:
    - implemented by
YAML
cat > "$vault/.obsidian/plugins/obsidian-tasks-plugin/data.json" <<'JSON'
{"globalFilter":"#task","statusSettings":{"coreStatuses":[{"symbol":" ","name":"Todo","type":"TODO"},{"symbol":"x","name":"Done","type":"DONE"}],"customStatuses":[{"symbol":"-","name":"Cancelled","type":"CANCELLED"}]}}
JSON
echo '# Inbox' > "$vault/mac_inbox.md"
cat > "$vault/tasks.md" <<'MD'
- [ ] #task Target ^target
- [ ] #task Plan the trip ^trip
  - 🪢 **LINKS:** superseded by [[tasks#^target]] · follow-up of [[tasks#^target]]
- [ ] #task Book the hotel ^hotel
  - 🪢 **LINKS:** superseded by [[tasks#^trip]] · follow-up of [[tasks#^trip]]
- [ ] #task Pack ^pack
  - 🪢 **LINKS:** duplicate of [[tasks#^trip]] · implemented by [[tasks#^hotel]] · see [[tasks#^target]]
- [ ] #task Print the map ^map
  - 🪢 **LINKS:** polishes [[tasks#^trip]] · chat about [[tasks#^target]]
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

# persist NAME WANTED_OK: keep Bob's answer, with the scratch path made stable
persist() {
  python3 - "$scratch_root/raw.json" "$fixtures/relation-describe-$1.json" \
    "$scratch_root" "$stable_root" "$2" <<'PY'
import json
import pathlib
import sys

source, destination, scratch_root, stable_root, wanted = sys.argv[1:]
raw = pathlib.Path(source).read_text()
for prefix in ("/private" + scratch_root, scratch_root):
    raw = raw.replace(prefix, stable_root)
if json.loads(raw).get("ok") is not (wanted == "true"):
    sys.exit(f"unexpected answer for {destination}: {raw}")
pathlib.Path(destination).write_text(raw)
PY
}

# complete DRAFT NAME, with the caret at the end of the draft
complete() {
  run_bob capture-complete --cursor "$(printf '%s' "$1" | wc -c | tr -d ' ')" \
    --format json -- "$1" > "$scratch_root/raw.json"
  persist "complete-$2" true
}

parse() {
  run_bob capture-parse --format json -- "$1" > "$scratch_root/raw.json"
  persist "parse-$2" true
}

preview() {
  run_bob capture --dry-run --format json -- "$1" > "$scratch_root/raw.json"
  persist "preview-$2" true
}

describe() {
  run_bob relations describe --format json -- "$1" "$2" > /dev/null
}

describe 'duplicate of' 'The same work written down twice; the other task is the one to keep.'
describe 'superseded by' 'The other task replaces it, so nobody needs to do it.'
describe 'follow-up of' "It continues the other task's work."
describe 'implemented by' 'The other task does the work it asked for.'
describe 'polishes' 'It cleans up small rough edges the other task left behind.'
run_bob relations hide 'polishes' > /dev/null
run_bob relations hide 'chat about' > /dev/null

token='New task ~tasks:target'
flipped='New task ~~tasks:target'

# The label list, for a new task and for an existing owner.
complete "$token|" open
complete "$token|\"" catalog
complete "$flipped|\"" flipped-catalog
complete 'Note @tasks+pack ~tasks:target|"' owner-catalog
run_bob relations list --hidden --format json > "$scratch_root/raw.json"
persist hidden true

# Typed rows: a new label, its close matches, and the offered inverse.
complete "$token|\"builds on" new
complete "$token|\"follow-up" near
complete "$token|\"supersedes" inverse
complete "$flipped|\"superseded by" flipped-typed

# The picker's already-linked row carries the label's meaning.
complete 'Note @tasks+trip ~' picker

# Every draft the question can leave behind, plus the one it starts from.
parse "$token|" open
parse "$token|\"builds on\"" new
parse "$token||\"builds on\"" once
parse "$token|\"follow-up of\"" near
parse "$flipped|\"superseded by\"" flipped
parse $'@tasks\n- One ^one\n- Two ~^one|"builds on"' list
preview "$token|\"builds on\"" new
preview "$token||\"builds on\"" once
preview "$token|\"follow-up of\"" near
preview "$flipped|\"superseded by\"" flipped

run_bob relations rename --dry-run --format json -- 'see' 'see also' \
  > "$scratch_root/raw.json"
persist rename true

sentence="It starts from the other task's result."
save() {
  run_bob relations describe --via bob-mac-capture --format json -- \
    "$1" "$2" > "$scratch_root/raw.json" || true
}
save 'recurred from' "$sentence"
persist refused false
save 'builds on' "$sentence"
persist saved true
save 'builds on' "$sentence"
persist unchanged false
preview "$token|\"builds on\"" new-described

echo "Generated relation-describe fixtures with $(run_bob --version | head -n 1)"
