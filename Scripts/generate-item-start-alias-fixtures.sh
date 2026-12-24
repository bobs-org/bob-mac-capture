#!/usr/bin/env bash
# Generate truthful item-start `/` and `\` alias fixtures from a real Bob.
#
#   BOB_BIN=/path/to/bob-cli/target/debug/bob Scripts/generate-item-start-alias-fixtures.sh
#
# Needs grammar 60 or later: an item-start `/` types `#` (`hash_item_start`)
# and an item-start `\` types `%` (`directive_menu`). Vault, config, cache, and
# clock are isolated and pinned; never use PATH bob. Every command only reads.
#
# The *-old-bob.json and capture-rewrite-dot-alias-item-start*.json fixtures
# record older Bobs, so this script does not write them.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (for example bob-cli/target/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-item-start-alias-fixtures.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-item-start-alias-fixture-vault"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$vault/2026" "$scratch_root/cache"
printf 'plan:\n  default_type: BUILD\ntypes:\n  BUILD: yellow\n  FIX: blue\n' \
  > "$scratch_root/config.yml"
printf '# Mac inbox\n\n## Tasks\n' > "$vault/mac_inbox.md"
printf '## Pomodoros\n- [x] (0800-0830) — FIX\n' > "$vault/2026/20261030.md"

export BOB_DIR="$vault"
export BOB_CONFIG_FILE="$scratch_root/config.yml"
export BOB_DAY_FILE="$vault/2026/20261030.md"
export BOB_NOW="2026-10-30 09:00:00"
export XDG_CACHE_HOME="$scratch_root/cache"

# persist FIXTURE COMMAND...: run Bob and keep its JSON under a stable root.
persist() {
  local out="$1"
  shift
  "$bob_bin" "$@" > "$scratch_root/raw.json"
  python3 - "$scratch_root" "$stable_root" "$fixtures/$out" <<'PY'
import json
import pathlib
import sys

scratch, stable, destination = sys.argv[1:]
text = pathlib.Path(scratch, "raw.json").read_text()
text = text.replace("/private" + scratch, stable).replace(scratch, stable)
json.loads(text)
pathlib.Path(destination).write_text(text)
PY
}

rewrite() {
  persist "$1" capture-rewrite --cursor "$3" --format json -- "$2"
}

later=$'☕ Buy milk\n\n'

rewrite capture-rewrite-slash-alias-item-start.json '/' 1
rewrite capture-rewrite-slash-alias-item-start-later.json "${later}/" 15
rewrite capture-rewrite-slash-alias-item-start-separated-suffix.json '/ stranded' 1
rewrite capture-rewrite-backslash-alias-item-start.json '\' 1
rewrite capture-rewrite-backslash-alias-item-start-later.json "${later}\\" 15
rewrite capture-rewrite-backslash-alias-item-start-separated-suffix.json '\ stranded' 1
rewrite capture-rewrite-backslash-alias-continuation.json $'jot idea\n\\' 10
rewrite capture-rewrite-alias-tip-hash-item-start-slash.json '#' 1
rewrite capture-rewrite-alias-tip-directive-item-start.json '%' 1

persist capture-parse-directive-item-start.json capture-parse --format json -- '%'
persist capture-parse-directive-item-start-later.json \
  capture-parse --format json -- "${later}%"
persist capture-complete-directive-item-start.json \
  capture-complete -b "$vault" --cursor 1 --format json -- '%'
persist capture-complete-directive-item-start-later.json \
  capture-complete -b "$vault" --cursor 15 --format json -- "${later}%"

echo "Generated item-start alias fixtures with $("$bob_bin" --version)"
