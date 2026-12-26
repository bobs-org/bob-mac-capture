#!/usr/bin/env bash
# Generate truthful File under fixtures from a landed Bob: a task beside a pasted
# URL list, one parent choice at a time, and the route menus beside a link.
# Follows Scripts/generate-draft-link-fixtures.sh conventions: isolated vault,
# explicit BOB_BIN (never PATH bob), documented inputs.
#
# Inputs (scratch vault only):
#   vault: `sase.md` and `books.md` areas, `gkeep_inbox.md` (an area that is an
#     inbox because its parent is `inbox.md`), and an absent `mac_inbox.md`.
#   drafts: the list with no parent, after each choice, and with one parent for
#     every link; one link alone; and `@` routes beside a link and a task.
#
# Outputs: capture-parse, `capture --dry-run`, capture-complete at the draft's
# end, and capture-targets. Every refusing draft is also really submitted, and the
# script fails unless that refuses the same way and leaves the vault alone.
# No commit ever succeeds.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-ref-parent-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-ref-parent-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" "$vault/.obsidian"
: > "$scratch_root/config.yml"

area() {
  printf -- '---\ntype: "[[area]]"\n%s---\n# %s\n\n## Tasks\n' "$3" "$2" > "$vault/$1.md"
}
area inbox Inbox ''
area gkeep_inbox 'Keep Inbox' $'parent: "[[inbox]]"\n'
area books Books ''
area sase SASE ''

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

# persist NAME OK, where OK is the `ok` the reply must report
persist() {
  python3 - "$scratch_root/raw.json" "$fixtures/ref-parent-$1.json" \
    "$scratch_root" "$stable_root" "$2" <<'PY'
import json
import pathlib
import sys

source, destination, scratch_root, stable_root, ok = sys.argv[1:]
raw = pathlib.Path(source).read_text()
for prefix in ("/private" + scratch_root, scratch_root):
    raw = raw.replace(prefix, stable_root)
if json.loads(raw).get("ok") is not (ok == "true"):
    sys.exit(f"unexpected bob reply for {destination}: {raw}")
pathlib.Path(destination).write_text(raw)
PY
}

parse() {
  run_bob capture-parse --format json -- "$1" > "$scratch_root/raw.json"
  persist "parse-$2" true
}

complete() {
  run_bob capture-complete --cursor "$(printf '%s' "$1" | wc -c | tr -d ' ')" \
    --format json -- "$1" > "$scratch_root/raw.json"
  persist "complete-$2" true
}

preview() {
  run_bob capture --dry-run --no-clip --format json -- "$1" > "$scratch_root/raw.json"
  persist "preview-$2" true
}

vault_state() {
  (cd "$vault" && find . -type f -exec cksum {} + | sort)
}

refuse() {
  local before status run
  before="$(vault_state)"
  for run in dry real; do
    status=0
    if [[ "$run" == dry ]]; then
      run_bob capture --dry-run --no-clip --format json -- "$1" > "$scratch_root/dry.json" || status=$?
    else
      run_bob capture --no-clip --format json -- "$1" > "$scratch_root/real.json" || status=$?
    fi
    [[ "$status" == 2 ]] || { echo "expected exit 2, got $status: $1" >&2; exit 1; }
  done
  cmp "$scratch_root/dry.json" "$scratch_root/real.json"
  [[ "$(vault_state)" == "$before" ]] || { echo "a refusal wrote the vault" >&2; exit 1; }
  mv "$scratch_root/dry.json" "$scratch_root/raw.json"
  persist "preview-$2" false
}

# `ø` has two UTF-8 bytes and no canonical decomposition: macOS `Process` would
# hand Bob different bytes for an accent such as `é`.
task=$'Buy smørrebrød\n\n'
none="${task}"$'https://example.com/1\nhttps://example.com/2'
first="${task}"$'https://example.com/1 @sase\nhttps://example.com/2'
done="${task}"$'https://example.com/1 @sase\nhttps://example.com/2 @books'
all="${task}"$'https://example.com/1 @sase\nhttps://example.com/2 @sase'

parse "$none" none
parse "$first" first
parse "$done" done
parse "$all" all
refuse "$none" none
refuse "$first" first
preview "$done" done
preview "$all" all
refuse 'https://example.com/captured' link

parse 'https://example.com/1 @' route-bare
parse 'https://example.com/1 %l @' route-listen
parse 'https://example.com/1 @gk' route-typed
parse 'https://example.com/1 @sase' route-set
parse 'Buy milk @' route-task
complete 'https://example.com/1 @' route-bare
complete 'https://example.com/1 %l @' route-listen
complete 'Buy milk @' route-task

run_bob capture-targets --format json > "$scratch_root/raw.json"
persist targets true

bob_version="$("$bob_bin" --version 2>/dev/null || echo unknown)"
bob_commit="${BOB_COMMIT:-unknown}"
cat > "$fixtures/ref-parent-fixtures-README.md" <<MD
# File under fixtures

Generated by \`Scripts/generate-ref-parent-fixtures.sh\` from
\`$bob_version\` (bob-cli commit \`$bob_commit\`).

- vault: \`sase.md\` and \`books.md\`, plus \`inbox.md\` and its child \`gkeep_inbox.md\`, both inboxes
- clock: 2026-12-21 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
- the script holds the exact text of every draft

| Fixture (\`ref-parent-…\`) | What it covers |
| --- | --- |
| \`parse-none\`, \`preview-none\` | a task and two links with no parent; the refusal has two offsets |
| \`parse-first\`, \`preview-first\` | the first link filed; the refusal has one offset, moved by the edit |
| \`parse-done\`, \`preview-done\` | each link under its own parent; the dry run succeeds |
| \`parse-all\`, \`preview-all\` | one parent for both links |
| \`preview-link\` | the refusal of a link on its own |
| \`parse-route-bare\`, \`parse-route-listen\`, \`parse-route-task\` | an unfinished \`@\` beside a link, a link with \`%l\`, and a task |
| \`complete-route-bare\`, \`complete-route-listen\`, \`complete-route-task\` | their menus; only the task lists inboxes |
| \`parse-route-typed\`, \`parse-route-set\` | a link with a typed query and with a whole route |
| \`targets\` | the vault's targets with \`is_inbox\` |
MD
