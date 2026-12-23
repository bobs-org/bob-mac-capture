#!/usr/bin/env bash
# Generate truthful Task Wikilink (`((`) fixtures for links to the draft's own
# tasks, and the previews that warn about a block link that finds nothing, from
# a landed Bob. Follows Scripts/generate-draft-dependency-fixtures.sh
# conventions: isolated vault, explicit BOB_BIN (never PATH bob), documented
# inputs.
#
# Inputs (scratch vault only):
#   vault: `sase_bob.md` with a named, an ID-less and a closed task, and
#     `mac_inbox.md` with one named task, so vault rows compete for `bead`.
#   drafts: an `@sase_bob` list with a named task above the caret and an unnamed
#     one below it; a caret inside a closed `((bead))`; an unclosed multiword
#     token; two new-project siblings; a template Bob refuses to name; long
#     titles and IDs; and typed block links with a wrong and a right route.
#
# Outputs: capture-complete with --draft-candidates at the caret and at the
# token start, the same completion without it (what the app decodes from an
# older Bob), the closed scope, capture-parse, and `capture --dry-run`. Commit
# operations never run.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-draft-link-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-draft-link-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" "$vault/.obsidian"
: > "$scratch_root/config.yml"

cat > "$vault/sase_bob.md" <<'MD'
---
type: "[[area]]"
---
# Sase Bob

## Tasks

- [ ] #task Order new cables ^cables
- [ ] #task Sort the old bead drives
- [x] #task Retire bead store v1 [completion:: 2026-12-18] ^bead-v1
MD
cat > "$vault/mac_inbox.md" <<'MD'
---
type: "[[area]]"
---
# Mac Inbox

## Tasks

- [ ] #task Fix the bead parser ^bead-parser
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
  python3 - "$scratch_root/raw.json" "$fixtures/draft-link-$1.json" \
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

# complete BEFORE AFTER NAME [FLAG...], with the caret between BEFORE and AFTER
complete() {
  local before="$1" draft="$1$2" name="$3"
  shift 3
  run_bob capture-complete "$@" --cursor "$(byte_length "$before")" \
    --format json -- "$draft" > "$scratch_root/raw.json"
  persist "complete-$name"
}

preview() {
  run_bob capture --dry-run --no-clip --format json -- "$1" > "$scratch_root/raw.json"
  persist "preview-$2"
}

# Two UTF-8 bytes with no canonical decomposition: macOS `Process` would hand Bob
# different bytes for an accent such as `é`.
pick=$'@sase_bob\n- Create the bøb-beads dir ^bob-beads-dir\n- Plan the move ('
pick_tail=$'\n- Migrate bead creation'
mid=$'@sase_bob\n- Create the bøb-beads dir ^bob-beads-dir\n- Plan (('
mid_tail=$'ad)) then ship\n- Migrate bead creation'
multi=$'@sase_bob\n- Migrate bead creation\n- Move the bead cards ^cards\n- Plan (('
project=$'Trip @sase_bob^trip@\n- Book\n- Pay ^pay\n\nSee (('
template=$'Trip {0} @sase_bob^trip-{0}@ %t\n- Book ^book\n- Pay\n- see (('
template_tail=$'\n\none\ntwo'
long=$'Move every bead store @sase_bob^shared-bead-directory-migration@\n- Create the shared bead directory that every machine syncs before the nightly migration runs ^create-shared-bead-directory-before-nightly-migration\n- Migrate the bead creation workflow and every dependent agent card to the shared directory\n\nSee (('

complete "${pick}(" "$pick_tail" pick --draft-candidates --open-first
complete "${pick}(" "$pick_tail" older-bob --open-first
complete "${pick}(" "$pick_tail" closed --closed-tasks
complete "${mid}be" "$mid_tail" mid-caret --draft-candidates --open-first
complete "$mid" "be$mid_tail" mid-start --draft-candidates --open-first
complete "${multi}bead c" "" multi-caret --draft-candidates --open-first
complete "$multi" "bead c" multi-start --draft-candidates --open-first
complete "$project" "" project --draft-candidates --open-first
complete "$template" "$template_tail" disabled --draft-candidates --open-first
complete "$long" "" long --draft-candidates --open-first

parse "${pick}(${pick_tail}" pick
parse "${mid}be${mid_tail}" mid
parse "${multi}bead c" multi

preview $'Plan the move [[mac_inbox#^bob-beads-dir]] @sase_bob' lone
preview $'@sase_bob\n- Plan the move [[mac_inbox#^bob-beads-dir]]\n- Create the dir ^bob-beads-dir\n- Check [[mac_inbox#^bob-beads-dir]] and [[mac_inbox#^gone]]' bulk
preview $'@sase_bob\n- Plan the move [[sase_bob#^bob-beads-dir]]\n- Create the dir ^bob-beads-dir' fixed

bob_version="$("$bob_bin" --version 2>/dev/null || echo unknown)"
bob_commit="${BOB_COMMIT:-unknown}"
cat > "$fixtures/draft-link-fixtures-README.md" <<MD
# Draft task link fixtures

Generated by \`Scripts/generate-draft-link-fixtures.sh\` from
\`$bob_version\` (bob-cli commit \`$bob_commit\`, grammar 54).

- vault: \`sase_bob.md\` (\`^cables\`, one task without an ID, closed \`^bead-v1\`) and \`mac_inbox.md\` (\`^bead-parser\`)
- clock: 2026-12-21 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
- the script holds the exact text and caret of every draft

| Fixture (\`draft-link-…\`) | What it covers |
| --- | --- |
| \`complete-pick\` | \`((\` between a named task above and an unnamed one below, after a multi-byte title |
| \`complete-older-bob\` | the same completion without \`--draft-candidates\` |
| \`complete-closed\` | the same token with \`--closed-tasks\`, which never lists draft tasks |
| \`complete-mid-caret\`, \`complete-mid-start\` | a caret inside \`((bead))\`; both cursors answer with the whole token |
| \`complete-multi-caret\`, \`complete-multi-start\` | an unclosed \`((bead c\`; the token start answers with a shorter end |
| \`complete-project\` | two new-project siblings that share one item number |
| \`complete-disabled\` | template tasks Bob will not link to |
| \`complete-long\` | long titles, IDs and note names for the render tests |
| \`parse-pick\`, \`parse-mid\`, \`parse-multi\` | the spans that ask for draft rows |
| \`preview-lone\` | dry run: one item whose link finds no block |
| \`preview-bulk\` | dry run: two broken links on the batch, one of them typed twice |
| \`preview-fixed\` | dry run: the same draft with the route corrected |
MD
