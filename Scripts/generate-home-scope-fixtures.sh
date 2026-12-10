#!/usr/bin/env bash
# Generate truthful task-home route-scope (`@4`-`@7`) fixtures from a landed
# Bob binary. Follows Scripts/generate-route-scope-fixtures.sh conventions:
# isolated vault, explicit BOB_BIN (never PATH bob), documented inputs. The
# album/notebook/prose fixtures that script writes stay frozen at their older
# Bob, so they keep proving how a Bob without the header fields renders.
#
# Inputs (scratch vault only):
#   config: capture.route_scopes {1: album, 2: notebook, 3: prose, 4: leaf,
#     5: root, 6: project, 7: area}; no route_scope_expand.
#   expand config: the same scopes plus route_scope_expand: unique.
#   partial config: only {4: leaf, 5: root}, so `leaf` has no broader digit.
#   vault (parent links in brackets):
#     root.md (the vault root, with stray area frontmatter: never a row)
#     areas: dev [root], cash [root], job [root], mac_inbox [root] (inbox)
#     root projects: sase [dev], bob [dev], job_2026 [job],
#       sase_blog [sase] (root: true)
#     leaf projects: sase_monitor [sase], sase_memory [sase],
#       sase_agent_handoff_successor_launch_reliability [sase],
#       sase_blog_post-2027 [sase_blog], bob_git [bob],
#       job_email_recruiters [job_2026]
#     terminal project: sase_retired [sase] (status: done; never a row)
#
# Outputs: the bare `@4`-`@7` menus, the ambiguous `@6sase`, the empty
# `@4xyz` (broader `@6`), `@7xyz` (broader `@5`), `@5xyz` (no broader), and
# `@4xyz` under the partial config (no broader). The expand pass records the
# unique segment matches `@4mon` (overtype `itor`), `@4mo`, `@4post`
# (overtype `-2027`), and `@6g` (`bob_git`, overtype `it`); the unique stem
# prefixes `@4job` (overtype `_email_recruiters`), `@5d` (`dev`, overtype
# `ev`), and `@7c` (overtype `ash`); the ambiguous `@4m`; the bare `@4` and
# `@7` menus a peel reopens; and the bare `@` an item-start `.` alias opens.
# Commit operations never run.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-home-scope-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-home-scope-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
config="$scratch_root/config.yml"
expand_config="$scratch_root/expand-config.yml"
partial_config="$scratch_root/partial-config.yml"
cache="$scratch_root/cache"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$cache" "$vault/.obsidian"

cat > "$config" <<'YAML'
capture:
  route_scopes:
    1: album
    2: notebook
    3: prose
    4: leaf
    5: root
    6: project
    7: area
YAML
cat > "$expand_config" <<'YAML'
capture:
  route_scopes:
    1: album
    2: notebook
    3: prose
    4: leaf
    5: root
    6: project
    7: area
  route_scope_expand: unique
YAML
cat > "$partial_config" <<'YAML'
capture:
  route_scopes:
    4: leaf
    5: root
YAML

note() {
  local stem="$1"
  shift
  printf '%s\n' "$@" > "$vault/$stem.md"
}
area() {
  local stem="$1" parent="$2" summary="${3:-}"
  if [[ -n "$summary" ]]; then
    note "$stem" '---' 'type: "[[area]]"' "parent: \"[[$parent]]\"" "summary: $summary" '---' \
      "# $stem"
  else
    note "$stem" '---' 'type: "[[area]]"' "parent: \"[[$parent]]\"" '---' "# $stem"
  fi
}
project() {
  local stem="$1" parent="$2" summary="$3" extra="${4:-}" status="${5:-wip}"
  local lines=('---' 'type: "[[project]]"' "parent: \"[[$parent]]\"")
  [[ -n "$summary" ]] && lines+=("summary: $summary")
  [[ -n "$extra" ]] && lines+=("$extra")
  lines+=("status: $status" '---' '- [ ] #task #prj Ship it ^prj')
  note "$stem" "${lines[@]}"
}

note root '---' 'type: "[[area]]"' 'summary: Vault root' '---' '# Root'
area dev root "Software projects"
area cash root "Money in and out"
area job root
area mac_inbox root "Default capture target"
project sase dev "Agent tooling"
project bob dev ""
project job_2026 job ""
project sase_blog sase "Posts about agent tooling" "root: true"
project sase_monitor sase "Watch long commands without blocking a turn"
project sase_memory sase ""
project sase_agent_handoff_successor_launch_reliability sase \
  "Keep a successor agent launching reliably after every staged handoff, even under load"
project "sase_blog_post-2027" sase_blog "The 2027 launch post"
project bob_git bob ""
project job_email_recruiters job_2026 "Reply to recruiters"
project sase_retired sase "" "" done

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
  local draft="$1" out="$2" config_file="${3:-$config}"
  local cursor
  cursor="$(printf '%s' "$draft" | wc -c | tr -d ' ')"
  run_bob "$config_file" capture-complete --cursor "$cursor" --format json -- "$draft" \
    > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
}

expand() {
  complete "$1" "$2" "$expand_config"
}

# Menus (no expansion setting). Each completion's cursor is the draft's end.
parse "@4" home-scope-parse-leaf-bare.json
complete "@4" home-scope-complete-leaf-bare.json
parse "@5" home-scope-parse-root-bare.json
complete "@5" home-scope-complete-root-bare.json
parse "@6" home-scope-parse-project-bare.json
complete "@6" home-scope-complete-project-bare.json
parse "@7" home-scope-parse-area-bare.json
complete "@7" home-scope-complete-area-bare.json
parse "@6sase" home-scope-parse-project-sase.json
complete "@6sase" home-scope-complete-project-sase.json
parse "@4mon" home-scope-parse-leaf-mon.json
complete "@4mon" home-scope-complete-leaf-mon.json
parse "@4xyz" home-scope-parse-leaf-empty.json
complete "@4xyz" home-scope-complete-leaf-empty.json
parse "@5xyz" home-scope-parse-root-empty.json
complete "@5xyz" home-scope-complete-root-empty.json
parse "@7xyz" home-scope-parse-area-empty.json
complete "@7xyz" home-scope-complete-area-empty.json
complete "@4xyz" home-scope-complete-leaf-empty-partial.json "$partial_config"

# Expansion pass (route_scope_expand: unique), plus the drafts the
# expansions, peels, absorption, and the `.` alias reach.
parse "@" home-scope-parse-bare-route.json "$expand_config"
parse "@4m" home-scope-parse-leaf-m.json "$expand_config"
parse "@4mo" home-scope-parse-leaf-mo.json "$expand_config"
parse "@4post" home-scope-parse-leaf-post.json "$expand_config"
parse "@4job" home-scope-parse-leaf-job.json "$expand_config"
parse "@7c" home-scope-parse-area-c.json "$expand_config"
parse "@5d" home-scope-parse-root-d.json "$expand_config"
parse "@6g" home-scope-parse-project-g.json "$expand_config"
parse "@sase_monitor" home-scope-parse-sase-monitor.json "$expand_config"
parse "@sase_blog_post-2027" home-scope-parse-sase-blog-post.json "$expand_config"
parse "@job_email_recruiters" home-scope-parse-job-email-recruiters.json "$expand_config"
parse "@cash" home-scope-parse-cash.json "$expand_config"
expand "@" home-scope-expand-complete-bare-route.json
expand "@4" home-scope-expand-complete-leaf-bare.json
expand "@4m" home-scope-expand-complete-leaf-m.json
expand "@4mo" home-scope-expand-complete-leaf-mo.json
expand "@4mon" home-scope-expand-complete-leaf-mon.json
expand "@4post" home-scope-expand-complete-leaf-post.json
expand "@4job" home-scope-expand-complete-leaf-job.json
expand "@7" home-scope-expand-complete-area-bare.json
expand "@7c" home-scope-expand-complete-area-c.json
expand "@5d" home-scope-expand-complete-root-d.json
expand "@6g" home-scope-expand-complete-project-g.json

bob_version="$("$bob_bin" --version 2>/dev/null || echo unknown)"
bob_commit="${BOB_COMMIT:-unknown}"
cat > "$fixtures/home-scope-fixtures-README.md" <<MD
# Task-home route-scope fixtures

Generated by \`Scripts/generate-home-scope-fixtures.sh\` from \`$bob_version\`
(bob-cli commit \`$bob_commit\`). Task-home kinds \`leaf\`, \`root\`,
\`project\`, and \`area\` ride the grammar-46 route-scope overlay.

- config: \`capture.route_scopes\` {1: album, 2: notebook, 3: prose, 4: leaf,
  5: root, 6: project, 7: area}, no \`route_scope_expand\` (no \`auto_apply\`)
- partial config: {4: leaf, 5: root} only, so \`leaf\` reports no \`broader\`
- \`home-scope-expand-*\` completions add \`route_scope_expand: unique\`
- clock: 2026-12-10 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
- vault: areas \`dev\`, \`cash\`, \`job\`, \`mac_inbox\` (the inbox row); root
  projects \`sase\`, \`bob\`, \`job_2026\`, \`sase_blog\` (\`root: true\`);
  leaves \`sase_monitor\`, \`sase_memory\`,
  \`sase_agent_handoff_successor_launch_reliability\`,
  \`sase_blog_post-2027\`, \`bob_git\`, \`job_email_recruiters\`; terminal
  \`sase_retired\`; \`root.md\` with stray area frontmatter

Every completion's cursor is the end of its draft.

| Draft | Parse | Complete |
| --- | --- | --- |
| \`@4\` | home-scope-parse-leaf-bare.json | home-scope-complete-leaf-bare.json |
| \`@5\` | home-scope-parse-root-bare.json | home-scope-complete-root-bare.json |
| \`@6\` | home-scope-parse-project-bare.json | home-scope-complete-project-bare.json |
| \`@7\` | home-scope-parse-area-bare.json | home-scope-complete-area-bare.json |
| \`@6sase\` | home-scope-parse-project-sase.json | home-scope-complete-project-sase.json |
| \`@4mon\` | home-scope-parse-leaf-mon.json | home-scope-complete-leaf-mon.json |
| \`@4xyz\` | home-scope-parse-leaf-empty.json | home-scope-complete-leaf-empty.json |
| \`@5xyz\` | home-scope-parse-root-empty.json | home-scope-complete-root-empty.json |
| \`@7xyz\` | home-scope-parse-area-empty.json | home-scope-complete-area-empty.json |
| \`@4xyz\` (partial) | (none) | home-scope-complete-leaf-empty-partial.json |

Expansion pass (\`route_scope_expand: unique\`):

| Draft | Parse | Complete |
| --- | --- | --- |
| \`@\` | home-scope-parse-bare-route.json | home-scope-expand-complete-bare-route.json |
| \`@4\` | home-scope-parse-leaf-bare.json | home-scope-expand-complete-leaf-bare.json |
| \`@4m\` | home-scope-parse-leaf-m.json | home-scope-expand-complete-leaf-m.json |
| \`@4mo\` | home-scope-parse-leaf-mo.json | home-scope-expand-complete-leaf-mo.json |
| \`@4mon\` | home-scope-parse-leaf-mon.json | home-scope-expand-complete-leaf-mon.json |
| \`@4post\` | home-scope-parse-leaf-post.json | home-scope-expand-complete-leaf-post.json |
| \`@4job\` | home-scope-parse-leaf-job.json | home-scope-expand-complete-leaf-job.json |
| \`@7\` | home-scope-parse-area-bare.json | home-scope-expand-complete-area-bare.json |
| \`@7c\` | home-scope-parse-area-c.json | home-scope-expand-complete-area-c.json |
| \`@5d\` | home-scope-parse-root-d.json | home-scope-expand-complete-root-d.json |
| \`@6g\` | home-scope-parse-project-g.json | home-scope-expand-complete-project-g.json |
| \`@sase_monitor\` | home-scope-parse-sase-monitor.json | (none; a home row opens no menu) |
| \`@sase_blog_post-2027\` | home-scope-parse-sase-blog-post.json | (none) |
| \`@job_email_recruiters\` | home-scope-parse-job-email-recruiters.json | (none) |
| \`@cash\` | home-scope-parse-cash.json | (none) |
MD
