#!/usr/bin/env bash
# Record the words Bob offers for a spelling check: the parse of a plain draft
# (`spelling-sample-parse.json`), of the same draft once it is fixed
# (`spelling-fixed-parse.json`), and of one that misspells words in a URL, code,
# a route, a block ID, and a recipe (`spelling-syntax-parse.json`). Also record
# the words of a small vault (`spelling-lexicon.json`).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-spelling-fixture.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" "$vault"

# `forcast` is a typo common enough to be in the list, and `vimium` a good word
# that macOS does not know. `abuot` is in too few notes to count.
printf -- '---\ntype: area\n---\n\n# Health\n\n## Teeth\n\nThe forcast and vimium.\n' \
  > "$vault/health.md"
printf 'A vimium forcast, abuot now.\n' > "$vault/one.md"
printf 'Another forcast for Vimium.\n' > "$vault/two.md"

# record NAME ARGUMENT...
record() {
  local name="$1"
  shift
  env -i \
    PATH="$PATH" \
    HOME="$scratch_root" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_DIR="$vault" \
    BOB_NOW="2026-12-28 09:30:00" \
    BOB_REF_JOBS_KICK=off \
    TZ="UTC0" \
    "$bob_bin" "$@" \
    | python3 -c '
import json, sys
print(json.dumps(json.load(sys.stdin), indent=2, ensure_ascii=False))
' > "$fixtures/spelling-$name.json"
}

record sample-parse capture-parse --format json -- \
  'Ask teh dentist abuot the crown @health#Teeth %p1'
record fixed-parse capture-parse --format json -- \
  'Ask the dentist about the crown @health#Teeth %p1'
record syntax-parse capture-parse --format json -- \
  'Read teh `abuot` page https://abuot.example/teh @recieve:seperate-id %sase: Ask teh dentist abuot it'
record lexicon capture-lexicon --format json

echo "wrote spelling-*.json"
