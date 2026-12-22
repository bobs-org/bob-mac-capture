#!/usr/bin/env bash
# Generate truthful same-capture dependency (`&-`, `&^id`, grammar 53) fixtures
# from a landed Bob. Follows Scripts/generate-task-tag-fixtures.sh conventions:
# isolated vault, explicit BOB_BIN (never PATH bob), documented inputs.
#
# Inputs (scratch vault only):
#   vault: `bob.md` with one open task and `sase.md` with one hyphenated open
#     task, so vault rows and the exact `-` filter both have a competitor.
#   drafts: a three-task `@bob` capture whose item 1 is named, item 2 is not,
#     and whose caret item is third; a cycle Bob disables; finished `&-`,
#     `&^id`, `*^id`, and `~~^id` references; an unknown `&^id`; a new project
#     whose tasks own `&`, `*`, `~`, and `~~` edges, two of them with one title.
#
# Outputs: capture-complete with --draft-candidates, the same completion
# without it (what the app decodes from an older Bob), capture-parse, and
# `capture --dry-run`. Commit operations never run.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-draft-dependency-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-draft-dependency-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin"
: > "$scratch_root/config.yml"

# Blocking a task needs the Tasks plugin's Blocked status.
cat > "$vault/.obsidian/plugins/obsidian-tasks-plugin/data.json" <<'JSON'
{"statusSettings":{"coreStatuses":[{"symbol":" ","name":"Todo","nextStatusSymbol":"x","availableAsCommand":true,"type":"TODO"},{"symbol":"x","name":"Done","nextStatusSymbol":" ","availableAsCommand":true,"type":"DONE"}],"customStatuses":[{"symbol":"?","name":"Blocked","nextStatusSymbol":" ","availableAsCommand":true,"type":"ON_HOLD"}]}}
JSON
cat > "$vault/bob.md" <<'MD'
---
type: "[[area]]"
---
# Bob

## Tasks

- [ ] #task Order new cables ^cables
MD
cat > "$vault/sase.md" <<'MD'
---
type: "[[area]]"
---
# Sase

## Tasks

- [ ] #task Fix the deep-link parser ^deep-link
MD

run_bob() {
  env -u SASE_AGENT_NAME -u AI_AGENT \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_CONFIG_FILE="$scratch_root/config.yml" \
    BOB_DIR="$vault" \
    BOB_NOW="2026-12-21 09:00:00" \
    TZ=UTC0 \
    "$bob_bin" "$@"
}

persist() {
  python3 - "$scratch_root/raw.json" "$fixtures/draft-dependency-$1.json" \
    "$scratch_root" "$stable_root" <<'PY'
import json
import pathlib
import sys

source, destination, scratch_root, stable_root = sys.argv[1:]
raw = pathlib.Path(source).read_text()
for prefix in ("/private" + scratch_root, scratch_root):
    raw = raw.replace(prefix, stable_root)
if json.loads(raw).get("ok") is not True:
    sys.exit(f"bob refused the input for {destination}: {raw}")
pathlib.Path(destination).write_text(raw)
PY
}

byte_length() {
  printf '%s' "$1" | wc -c | tr -d ' '
}

parse() {
  run_bob capture-parse --format json -- "$1" > "$scratch_root/raw.json"
  persist "parse-$2"
}

# complete DRAFT NAME [FLAG...], with the caret at the end of the draft
complete() {
  local draft="$1" name="$2"
  shift 2
  run_bob capture-complete "$@" --cursor "$(byte_length "$draft")" \
    --format json -- "$draft" > "$scratch_root/raw.json"
  persist "complete-$name"
}

preview() {
  run_bob capture --dry-run --format json -- "$1" > "$scratch_root/raw.json"
  persist "preview-$2"
}

named=$'@bob\n- Design the parser ^design\n- Write docs\n- Implement '
# Two UTF-8 bytes, and no canonical decomposition: macOS `Process` would hand Bob
# different bytes for an accent such as `é`.
unnamed=$'@bob\n- Design the parsør\n- Write docs\n- Implement '
cycle=$'@bob\n- Design the parser ^design &^docs\n- Write docs ^docs '

complete "${named}&" named --draft-candidates
complete "${named}&" older-bob
complete "${unnamed}&" unnamed --draft-candidates
complete "${cycle}&" cycle --draft-candidates
complete "${named}~" relation --draft-candidates --open-first

parse "${named}&" sigil
parse "${unnamed}&" unnamed
parse "${named}~" relation
parse $'@bob\n- Design the parser ^design\n- Write docs &-\n- Implement &^design *^docs' anchors
parse $'@bob\n- Write docs\n- Implement &-' previous-unnamed
parse $'@bob\n- Design ^design\n- Blocks it *^design\n- Links it ~~^design' hues
parse $'@bob\n- Design ^design\n- Implement &^nope' unknown

preview $'@bob\n- Design the parser ^design\n- Write docs &- &sase:deep-link\n- Implement &^design ~-|"starts after"' depends
preview $'@bob\n- Design the parser ^design\n- Prep *- *sase:deep-link' blocks
preview $'Plan trip @bob^trip@\n- Book hotel ^hotel &sase:deep-link *bob:cables\n- Pack ^bags &^hotel ~sase:deep-link\n- Pack ^gifts *- ~~bob:cables' project

bob_version="$("$bob_bin" --version 2>/dev/null || echo unknown)"
bob_commit="${BOB_COMMIT:-unknown}"
cat > "$fixtures/draft-dependency-fixtures-README.md" <<MD
# Same-capture dependency fixtures

Generated by \`Scripts/generate-draft-dependency-fixtures.sh\` from
\`$bob_version\` (bob-cli commit \`$bob_commit\`, grammar 54).

- vault: \`bob.md\` (\`^cables\`) and \`sase.md\` (\`^deep-link\`)
- clock: 2026-12-21 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
- every draft but \`preview-project\` is an \`@bob\` list; the script holds the exact text and caret

| Fixture (\`draft-dependency-…\`) | What it covers |
| --- | --- |
| \`complete-named\` | \`&\` below a named and an unnamed task: \`&-\` first, then \`&^design\` |
| \`complete-older-bob\` | the same completion without \`--draft-candidates\` |
| \`complete-unnamed\` | an unnamed earlier task with \`draft_edits\`, after a multi-byte title |
| \`complete-cycle\` | a draft row Bob disables because it would close a cycle |
| \`complete-relation\` | \`~\` with \`--open-first\` beside \`--draft-candidates\` |
| \`parse-sigil\`, \`parse-unnamed\`, \`parse-relation\` | the bare sigils that open those pickers |
| \`parse-anchors\` | resolved \`&-\` and \`&^design\`; \`*^docs\` names no task |
| \`parse-previous-unnamed\` | \`&-\` onto a task without an ID |
| \`parse-hues\` | \`*^id\` and \`~~^id\` sigils |
| \`parse-unknown\` | \`&^nope\`, an ID no draft task has |
| \`preview-depends\` | dry run: draft and vault prerequisites, and a labeled \`~-\` |
| \`preview-blocks\` | dry run: \`*-\` beside a vault \`*\` |
| \`preview-project\` | dry run: a new project whose tasks own the edges, two of them titled \`Pack\` |
MD
