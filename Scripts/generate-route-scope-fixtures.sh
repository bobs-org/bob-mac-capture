#!/usr/bin/env bash
# Generate truthful route-scope (`@<digit>`) fixtures from a landed Bob binary.
# Follows Scripts/generate-task-type-fixtures.sh conventions: isolated vault,
# explicit BOB_BIN (never PATH bob), documented inputs.
#
# Inputs (scratch vault only):
#   config: capture.route_scopes {1: album, 2: notebook, 3: prose}; no
#     route_scope_expand, so no response carries auto_apply.
#   vault:
#     body.md (area)
#     sase_blog_zettel.md (album, noun zettel) + sase_blog_zettel/first.md
#     subscriptions.md (album, noun subscription)
#     sase_blog_v1_draft.md (project; what an unscoped `@1` substring-matches)
#     python.md, vim.md (notebooks), vim_plugins.md (notebook under vim)
#     sase_blog_contents.md (prose, H2 Intro/Outro), word_of_day.md (article)
#
# Outputs cover capture-parse and capture-complete for the album scope (`@1`,
# `@1z`, the empty `@1q`, trailing `Title @1sa`), the notebook scope (`@2py`),
# the prose scope (`@3s`), and the drafts each accepted row continues into
# (`@sase_blog_zettel/`, `Title @sase_blog_zettel/`, `@sase_blog_contents#`).
# One parse of `@1` runs with an empty config to prove the unconfigured
# grammar. Commit operations never run.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-route-scope-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-route-scope-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
config="$scratch_root/config.yml"
empty_config="$scratch_root/empty-config.yml"
cache="$scratch_root/cache"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$cache" \
  "$vault/.obsidian" "$vault/sase_blog_zettel" "$vault/subscriptions"

cat > "$config" <<'YAML'
capture:
  route_scopes:
    1: album
    2: notebook
    3: prose
YAML
: > "$empty_config"

cat > "$vault/body.md" <<'MD'
---
type: "[[area]]"
---
# Body
MD
cat > "$vault/sase_blog_zettel.md" <<'MD'
---
parent: "[[body]]"
type: "[[album]]"
record: {noun: zettel}
---
# Zettel
MD
cat > "$vault/sase_blog_zettel/first.md" <<'MD'
---
title: First zettel
---
# First zettel
MD
cat > "$vault/subscriptions.md" <<'MD'
---
parent: "[[body]]"
type: "[[album]]"
record: {noun: subscription}
---
# Subscriptions
MD
cat > "$vault/sase_blog_v1_draft.md" <<'MD'
---
parent: "[[body]]"
type: "[[project]]"
---
# Blog v1 draft
MD
cat > "$vault/python.md" <<'MD'
---
parent: "[[body]]"
type: "[[notebook]]"
---

# **Python**
MD
cat > "$vault/vim.md" <<'MD'
---
parent: "[[body]]"
type: "[[notebook]]"
---

# **Vim**
MD
cat > "$vault/vim_plugins.md" <<'MD'
---
parent: "[[vim]]"
type: "[[notebook]]"
---

# **Vim** [[plugins]]
MD
cat > "$vault/sase_blog_contents.md" <<'MD'
---
type: "[[prose]]"
---
# Contents

## Intro

## Outro
MD
cat > "$vault/word_of_day.md" <<'MD'
---
type: "[[article]]"
---
# Word of the day

## Today
MD

run_bob() {
  local config_file="$1"
  shift
  env \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$cache" \
    BOB_CONFIG_FILE="$config_file" \
    BOB_DIR="$vault" \
    BOB_NOW="2026-12-10 09:00:00" \
    TZ=UTC0 \
    "$bob_bin" "$@"
}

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

parse() {
  local draft="$1" out="$2" config_file="${3:-$config}"
  run_bob "$config_file" capture-parse --format json -- "$draft" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
}

complete() {
  local draft="$1" cursor="$2" out="$3"
  run_bob "$config" capture-complete --cursor "$cursor" --format json -- "$draft" \
    > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
}

parse "@1" route-scope-parse-album-bare.json
complete "@1" 2 route-scope-complete-album-bare.json
parse "@1z" route-scope-parse-album-z.json
complete "@1z" 3 route-scope-complete-album-z.json
parse "@1q" route-scope-parse-album-empty.json
complete "@1q" 3 route-scope-complete-album-empty.json
parse "Title @1sa" route-scope-parse-trailing-album.json
complete "Title @1sa" 10 route-scope-complete-trailing-album.json
parse "@2py" route-scope-parse-notebook-py.json
complete "@2py" 4 route-scope-complete-notebook-py.json
parse "@3s" route-scope-parse-prose-s.json
complete "@3s" 3 route-scope-complete-prose-s.json
parse "@sase_blog_zettel/" route-scope-parse-album-accepted.json
complete "@sase_blog_zettel/" 18 route-scope-complete-album-accepted.json
parse "Title @sase_blog_zettel/" route-scope-parse-trailing-album-accepted.json
complete "Title @sase_blog_zettel/" 24 route-scope-complete-trailing-album-accepted.json
parse "@sase_blog_contents#" route-scope-parse-prose-accepted.json
complete "@sase_blog_contents#" 20 route-scope-complete-prose-accepted.json
parse "@1" route-scope-parse-unconfigured.json "$empty_config"

bob_version="$("$bob_bin" --version 2>/dev/null || echo unknown)"
bob_commit="${BOB_COMMIT:-unknown}"
cat > "$fixtures/route-scope-fixtures-README.md" <<MD
# Route-scope fixtures

Generated by \`Scripts/generate-route-scope-fixtures.sh\` from \`$bob_version\`
(bob-cli commit \`$bob_commit\`, grammar 48; route scopes shipped in grammar 46).

- config: \`capture.route_scopes\` {1: album, 2: notebook, 3: prose}, no
  \`route_scope_expand\` (no \`auto_apply\`)
- clock: 2026-12-10 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
- vault: albums \`sase_blog_zettel\` (one record \`first\`) and
  \`subscriptions\`; project \`sase_blog_v1_draft\`; notebooks \`python\`,
  \`vim\`, \`vim_plugins\`; prose \`sase_blog_contents\` (Intro, Outro) and
  article \`word_of_day\`
- \`route-scope-parse-unconfigured.json\` parses \`@1\` with an empty config

| Draft | Parse | Complete (cursor) |
| --- | --- | --- |
| \`@1\` | route-scope-parse-album-bare.json | route-scope-complete-album-bare.json (2) |
| \`@1z\` | route-scope-parse-album-z.json | route-scope-complete-album-z.json (3) |
| \`@1q\` | route-scope-parse-album-empty.json | route-scope-complete-album-empty.json (3) |
| \`Title @1sa\` | route-scope-parse-trailing-album.json | route-scope-complete-trailing-album.json (10) |
| \`@2py\` | route-scope-parse-notebook-py.json | route-scope-complete-notebook-py.json (4) |
| \`@3s\` | route-scope-parse-prose-s.json | route-scope-complete-prose-s.json (3) |
| \`@sase_blog_zettel/\` | route-scope-parse-album-accepted.json | route-scope-complete-album-accepted.json (18) |
| \`Title @sase_blog_zettel/\` | route-scope-parse-trailing-album-accepted.json | route-scope-complete-trailing-album-accepted.json (24) |
| \`@sase_blog_contents#\` | route-scope-parse-prose-accepted.json | route-scope-complete-prose-accepted.json (20) |
MD
