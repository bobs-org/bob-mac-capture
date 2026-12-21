#!/usr/bin/env bash
# Generate truthful `%o:<tag>` (task tag, grammar 53) fixtures from a landed Bob.
# Follows Scripts/generate-route-scope-fixtures.sh conventions: isolated vault,
# explicit BOB_BIN (never PATH bob), documented inputs.
#
# Inputs (scratch vault only):
#   config: empty, so Bob's built-in catalog applies (agent (a), off, on,
#     hide) and the capture is a human's.
#   agent config: `agent.name_env: [TASK_TAG_FIXTURE_AGENT]` with that variable
#     set, so Bob signs the capture as an agent and disables the agent row.
#   catalog-20 / catalog-100 configs: `capture.tags` with 20 or 100 tags after
#     the four built-ins, for the bounded, scrollable TAGS menu.
#   vault: one empty area note; no vault data reaches a TAGS row.
#
# Outputs cover capture-parse and capture-complete for the drafts a hosted
# test types through: the `%` menu's Tag row, bare `%o`, `%o:`, the `%o;`
# typo and its capture-rewrite, unique queries that carry `auto_apply`
# (`a`, `h`, `of`) and the menus their peels reopen, the exact `agent` that
# stays a menu, the ambiguous `o`, conflict-disabled rows after `%o:off`,
# the refused `%o:agnet`, both retired-tag teaching errors (`%o:agent_plan`,
# `%o:agent_research`) with no rewrite, and the obsolete `%o:p` /
# `%o:agent_p` queries that no longer expand. Commit operations never run.
# Grammar-50 older-client evidence stays in Tests/Fixtures/task-tag-grammar-50/.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-task-tag-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-task-tag-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
config="$scratch_root/config.yml"
agent_config="$scratch_root/agent-config.yml"
catalog20_config="$scratch_root/catalog-20-config.yml"
catalog100_config="$scratch_root/catalog-100-config.yml"
cache="$scratch_root/cache"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$cache" "$vault/.obsidian"

: > "$config"
cat > "$agent_config" <<'YAML'
agent:
  name_env:
    - TASK_TAG_FIXTURE_AGENT
YAML
write_catalog_config() {
  local path="$1" count="$2"
  {
    printf 'capture:\n  tags:\n'
    printf '    - tag: agent\n      accelerator: a\n'
    printf '    - "off"\n    - "on"\n    - hide\n'
    local index
    for ((index = 1; index <= count - 4; index++)); do
      printf '    - tag: project_%03d\n      description: Personal tag %d\n' "$index" "$index"
    done
  } > "$path"
}
write_catalog_config "$catalog20_config" 20
write_catalog_config "$catalog100_config" 100

cat > "$vault/inbox.md" <<'MD'
---
type: "[[area]]"
---
# Inbox

## Tasks
MD

run_bob() {
  local config_file="$1"
  shift
  env -u SASE_AGENT_NAME -u AI_AGENT -u TASK_TAG_FIXTURE_AGENT \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$cache" \
    BOB_CONFIG_FILE="$config_file" \
    BOB_DIR="$vault" \
    BOB_NOW="2026-12-15 09:00:00" \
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

byte_length() {
  printf '%s' "$1" | wc -c | tr -d ' '
}

parse() {
  local draft="$1" out="$2"
  run_bob "$config" capture-parse --format json -- "$draft" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
}

complete_with() {
  local config_file="$1" draft="$2" out="$3"
  run_bob "$config_file" capture-complete --cursor "$(byte_length "$draft")" \
    --format json -- "$draft" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
}

complete() {
  complete_with "$config" "$1" "$2"
}

parse_and_complete() {
  local draft="$1" stem="$2"
  parse "$draft" "task-tag-parse-${stem}.json"
  complete "$draft" "task-tag-complete-${stem}.json"
}

parse_and_complete "Review %" percent
parse_and_complete "Review %o" bare
parse_and_complete "Review %o:" sigil
parse_and_complete "Review %o;" semicolon
parse_and_complete "Review %o:a" a
parse_and_complete "Review %o:agent" agent
parse_and_complete "Review %o:agent_" agent-underscore
parse_and_complete "Review %o:agent_p" agent-p
parse_and_complete "Review %o:agent_plan" agent-plan
parse_and_complete "Review %o:agent_research" agent-research
parse_and_complete "Review %o:p" p
parse_and_complete "Review %o:o" o
parse_and_complete "Review %o:of" of
parse_and_complete "Review %o:off" off
parse_and_complete "Review %o:h" h
parse_and_complete "Review %o:hide" hide
parse_and_complete "Review %o:off %o:" off-sigil
parse_and_complete "Review %o:agnet" agnet
parse "Review %o:off %o:hide" task-tag-parse-off-hide.json

run_bob "$config" capture-rewrite --cursor "$(byte_length "Review %o;")" \
  --format json -- "Review %o;" > "$scratch_root/raw.json"
persist "$scratch_root/raw.json" task-tag-rewrite-semicolon.json

TASK_TAG_FIXTURE_AGENT=fixture-agent
agent_complete() {
  local draft="$1" out="$2"
  env -u SASE_AGENT_NAME -u AI_AGENT \
    TASK_TAG_FIXTURE_AGENT="$TASK_TAG_FIXTURE_AGENT" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$cache" \
    BOB_CONFIG_FILE="$agent_config" \
    BOB_DIR="$vault" \
    BOB_NOW="2026-12-15 09:00:00" \
    TZ=UTC0 \
    "$bob_bin" capture-complete --cursor "$(byte_length "$draft")" \
    --format json -- "$draft" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
}
agent_complete "Review %o:" task-tag-complete-agent-signed.json
agent_complete "Review %o:a" task-tag-complete-agent-signed-a.json

complete_with "$catalog20_config" "Review %o:" task-tag-complete-catalog-20.json
complete_with "$catalog100_config" "Review %o:" task-tag-complete-catalog-100.json

bob_version="$("$bob_bin" --version 2>/dev/null || echo unknown)"
bob_commit="${BOB_COMMIT:-unknown}"
cat > "$fixtures/task-tag-fixtures-README.md" <<MD
# Task-tag fixtures

Generated by \`Scripts/generate-task-tag-fixtures.sh\` from \`$bob_version\`
(bob-cli commit \`$bob_commit\`, grammar 53).

- config: empty, so Bob's built-in catalog applies: \`agent\` (accelerator
  \`a\`), \`off\`, \`on\`, \`hide\`
- agent config: \`agent.name_env\` names a set variable, so the agent row
  is disabled (\`task-tag-complete-agent-signed*.json\`)
- catalog configs: \`capture.tags\` lists the four built-ins plus 16 or 96
  personal \`project_NNN\` tags (\`task-tag-complete-catalog-{20,100}.json\`)
- clock: 2026-12-15 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
- grammar-50 older-client evidence stays in \`task-tag-grammar-50/\`

| Draft | Parse | Complete (cursor at end) |
| --- | --- | --- |
| \`Review %\` | task-tag-parse-percent.json | task-tag-complete-percent.json |
| \`Review %o\` | task-tag-parse-bare.json | task-tag-complete-bare.json |
| \`Review %o:\` | task-tag-parse-sigil.json | task-tag-complete-sigil.json |
| \`Review %o;\` | task-tag-parse-semicolon.json | task-tag-complete-semicolon.json |
| \`Review %o:a\` | task-tag-parse-a.json | task-tag-complete-a.json |
| \`Review %o:agent\` | task-tag-parse-agent.json | task-tag-complete-agent.json |
| \`Review %o:agent_\` | task-tag-parse-agent-underscore.json | task-tag-complete-agent-underscore.json |
| \`Review %o:agent_p\` | task-tag-parse-agent-p.json | task-tag-complete-agent-p.json |
| \`Review %o:agent_plan\` | task-tag-parse-agent-plan.json | task-tag-complete-agent-plan.json |
| \`Review %o:agent_research\` | task-tag-parse-agent-research.json | task-tag-complete-agent-research.json |
| \`Review %o:p\` | task-tag-parse-p.json | task-tag-complete-p.json |
| \`Review %o:o\` | task-tag-parse-o.json | task-tag-complete-o.json |
| \`Review %o:of\` | task-tag-parse-of.json | task-tag-complete-of.json |
| \`Review %o:off\` | task-tag-parse-off.json | task-tag-complete-off.json |
| \`Review %o:h\` | task-tag-parse-h.json | task-tag-complete-h.json |
| \`Review %o:hide\` | task-tag-parse-hide.json | task-tag-complete-hide.json |
| \`Review %o:off %o:\` | task-tag-parse-off-sigil.json | task-tag-complete-off-sigil.json |
| \`Review %o:agnet\` | task-tag-parse-agnet.json | task-tag-complete-agnet.json |
| \`Review %o:off %o:hide\` | task-tag-parse-off-hide.json | (none) |

\`task-tag-rewrite-semicolon.json\` is \`capture-rewrite\` of \`Review %o;\`
(cursor 10). Grammar-50 catalogs that still list \`#agent_plan\` stay in
\`task-tag-grammar-50/\`. Older-Bob proof for the retired \`off_clock\` kind
stays in the frozen grammar-2 directive fixtures
(\`directive-*-offclock.json\`).
MD
