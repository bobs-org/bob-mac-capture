#!/usr/bin/env bash
# Generate truthful clip-modifier fixtures (`%c!`, `%c*`, `%c:<name>`) from a real Bob.
# Follows Scripts/generate-task-tag-fixtures.sh conventions: isolated vault,
# explicit BOB_BIN (never PATH bob), documented inputs.
#
# Writes these files in Tests/Fixtures and nothing else:
#   clip-pin-parse-*.json    bob capture-parse spans with `clip: {source, file, count?}`
#   clip-pin-capture-*.json  bob capture --dry-run with saved clips, and refusals
#   clip-file-capture-*.json bob capture --dry-run with `snippet_preview`
#   clip-expand-*.json       bob capture-rewrite --expand-clip, and the `%c` menu
#   clip-fixtures-README.md  the draft and clipboard behind each fixture
#
# Inputs (scratch only):
#   vault: empty `dev.md` and `mac_inbox.md` areas and an empty daily note
#   clock: BOB_NOW=2026-10-30 14:15:00, TZ=UTC0
#   clipboard: BOB_CLIPBOARD_CMD and BOB_CLIPBOARD_HISTORY_CMD print scratch
#     files, so the real pasteboard is never read
#   saved clips: made by `bob capture-rewrite --expand-clip` from that
#     clipboard, then dated 2026-10-30 14:02:00 UTC (Bob reads the save time
#     from the file's modification time, which has no override)
#
# A saved attachment's name covers its source path, so the scratch root is one
# fixed folder. The script stops if that folder already exists.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi

minimum_grammar=57
scratch_root="/tmp/bob-mac-capture-clip-fixture"
if ! mkdir -m 0700 "$scratch_root"; then
  echo "Another run may be using $scratch_root. Remove it if not, then retry." >&2
  exit 1
fi
trap 'rm -rf -- "$scratch_root"' EXIT
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
clip_dir="$scratch_root/clipboard"
clip_file="$clip_dir/current.txt"
history_json="$clip_dir/history.json"
store="$scratch_root/state/bob-cli/capture/clips"
mkdir -p "$vault/2026" "$clip_dir" "$scratch_root/"{home,config,state,cache}
: > "$scratch_root/config.yml"

for area in dev mac_inbox; do
  printf -- '---\ntype: "[[area]]"\n---\n# %s\n\n## Tasks\n' "$area" > "$vault/$area.md"
done
printf '## Pomodoros\n' > "$vault/2026/20261030.md"

# Bob passes the entry count as an argument, which the mock ignores.
printf 'cat "%s"\n' "$history_json" > "$clip_dir/history.sh"
python3 - "$clip_dir" <<'PY'
import base64
import pathlib
import sys

clip_dir = pathlib.Path(sys.argv[1])
# A valid 1x1 PNG.
(clip_dir / "shot.png").write_bytes(
    base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmM"
        "IQAAAABJRU5ErkJggg=="
    )
)
PY

bob() {
  env -i \
    PATH="$PATH" \
    HOME="$scratch_root/home" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_CONFIG_FILE="$scratch_root/config.yml" \
    BOB_DIR="$vault" \
    BOB_DAY_FILE="$vault/2026/20261030.md" \
    BOB_NOW="2026-10-30 14:15:00" \
    BOB_CLIPBOARD_CMD="cat $clip_file" \
    BOB_CLIPBOARD_HISTORY_CMD="bash $clip_dir/history.sh" \
    TZ="UTC0" \
    "$bob_bin" "$@"
}

# Mock the clipboard: $1 describes it for the README, $2 is its text, and $3 is
# its history as a newest-first JSON array.
clip_desc=""
set_clip() {
  clip_desc="$1"
  printf '%s' "$2" > "$clip_file"
  printf '%s' "${3:-[]}" > "$history_json"
}

describe() {
  local text="$1"
  text="${text//$'\r'/\\r}"
  text="${text//$'\n'/\\n}"
  text="${text//|/\\|}"
  printf '%s' "$text"
}

manifest="$scratch_root/manifest.md"
{
  echo "| Fixture | Command | Draft | Clipboard |"
  echo "| --- | --- | --- | --- |"
} > "$manifest"
record() {
  printf '| `%s` | `%s` | `%s` | %s |\n' "$1" "$2" "$(describe "$3")" "$4" >> "$manifest"
}

persist() {
  python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$scratch_root/raw.json"
  cp "$scratch_root/raw.json" "$fixtures/$1"
}

parse() {
  bob capture-parse --format json -- "$2" > "$scratch_root/raw.json"
  persist "$1"
  record "$1" "capture-parse" "$2" "-"
}

# A capture dry run. $1 is the fixture, $2 the exit status to accept, then
# Bob's flags, `--`, and the draft.
capture() {
  local out="$1" expected="$2" status=0 reads="$clip_desc"
  shift 2
  bob capture -b "$vault" --format json --dry-run "$@" > "$scratch_root/raw.json" || status=$?
  if [[ "$status" != "$expected" ]]; then
    echo "capture for $out exited $status (expected $expected):" >&2
    cat "$scratch_root/raw.json" >&2
    exit 1
  fi
  persist "$out"
  [[ " $* " == *" --no-clip "* ]] && reads="-"
  local draft="${*: -1}"
  local flags="${*:1:$(($# - 2))}"
  record "$out" "capture --dry-run${flags:+ $flags}" "$draft" "$reads"
}

# Save the mocked clipboard and print its `%c:<name>` token. $1 is the star.
save_clip() {
  local draft="Fix issue $1"
  bob capture-rewrite --expand-clip --cursor "${#draft}" --format json -- "$draft" \
    > "$scratch_root/raw.json"
  python3 - "$scratch_root/raw.json" <<'PY'
import json
import re
import sys

reply = json.load(open(sys.argv[1]))
token = re.search(r"%c:[a-z]+-[0-9a-f]{16}!?", reply.get("text") or "")
if reply.get("rule") != "expand_clip" or token is None:
    sys.exit(f"no saved clip in {reply}")
print(token.group())
PY
}

# Expand the star that ends the text before `|`. $1 is the fixture.
expand() {
  local before="${2%%|*}" after="${2#*|}"
  bob capture-rewrite --cursor "$(printf '%s' "$before" | wc -c | tr -d ' ')" --expand-clip \
    --format json -- "$before$after" > "$scratch_root/raw.json"
  persist "$1"
  record "$1" "capture-rewrite --expand-clip" "$2" "$clip_desc"
}

complete() {
  bob capture-complete --all-tasks --cursor "${#2}" --format json -- "$2" \
    > "$scratch_root/raw.json"
  persist "$1"
  record "$1" "capture-complete" "$2" "-"
}

digest_of() {
  python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["clip_sha256"])' "$fixtures/$1"
}

grammar="$(bob capture-parse --format json -- probe \
  | python3 -c 'import json, sys; print(json.load(sys.stdin).get("grammar") or 0)')"
if ((grammar < minimum_grammar)); then
  echo "BOB_BIN reports grammar $grammar; rebuild it from a bob-cli with grammar >= $minimum_grammar." >&2
  exit 1
fi

# --- saved clips: an image, a table kept as a file, and three history values ---
table=$'NAME            READY   STATUS    AGE\n'
for ((pod = 1; pod <= 41; pod++)); do
  table+="$(printf 'worker-%-8d 1/1     Running   %dm' "$pod" "$pod")"$'\n'
done
table_desc="a 42-line table"
trace=$'assertion failed: left == right\n    at tests/cli/capture/clip.rs:88'
trace_desc="a two-line trace"

set_clip "the path of \`shot.png\`" "$clip_dir/shot.png"
image_token="$(save_clip '%c*')"
set_clip "$table_desc" "$table"
file_token="$(save_clip '%c!*')"
set_clip "three texts" 'newest' '["newest","ask bob @work","oldest"]'
history_token="$(save_clip '%c3*')"
missing_token='%c:image-7f3a9c124028b51e'
for saved in "$store"/*.json; do
  TZ=UTC0 touch -t 202610301402.00 "$saved"
done

# --- capture-parse: where each clip span's text comes from ---
mixed_draft="Fix issue $image_token"$'\n- detail %c'
parse clip-pin-parse-live.json 'Fix issue %c'
parse clip-pin-parse-live-file.json 'Fix issue %c3!'
parse clip-pin-parse-pinned.json "Fix issue $image_token"
parse clip-pin-parse-pinned-file.json "Fix issue $file_token"
parse clip-pin-parse-mixed.json "$mixed_draft"
parse clip-pin-parse-pending.json 'Fix issue %c*'
parse clip-pin-parse-malformed.json 'Fix issue %c0'
parse clip-pin-parse-missing.json "Fix issue $missing_token"

# --- saved clips: one site, several sites, mixed with live, and refusals ---
capture clip-pin-capture-image.json 0 --no-clip -- "Fix issue $image_token"
capture clip-pin-capture-file.json 0 --no-clip -- "Fix issue $file_token"
capture clip-pin-capture-history.json 0 --no-clip -- "Fix issue $history_token"
capture clip-pin-capture-two.json 0 --no-clip -- "Fix issue $image_token"$'\n'"- detail $file_token"
capture clip-pin-capture-missing.json 1 --no-clip -- "Fix issue $missing_token"
set_clip "\`hello-clip\`" 'hello-clip'
capture clip-pin-capture-mixed.json 0 -- "$mixed_draft"
capture clip-pin-capture-mixed-not-read.json 0 --no-clip -- "$mixed_draft"
mixed_digest="$(digest_of clip-pin-capture-mixed.json)"
set_clip "\`copied later\`" 'copied later'
capture clip-pin-capture-mixed-moved.json 0 -- "$mixed_draft"
capture clip-pin-capture-mixed-changed.json 2 --expect-clip-sha256 "$mixed_digest" -- "$mixed_draft"

# --- text saved as a file: what the linked note holds ---
set_clip "$trace_desc" "$trace"
capture clip-file-capture-short.json 0 -- 'Fix issue %c!'
capture clip-file-capture-sites.json 0 -- $'Fix issue %c!\n- detail %c!'
set_clip "$table_desc" "$table"
capture clip-file-capture-long.json 0 -- 'Fix issue %c!'
set_clip "$trace_desc, then $table_desc" "$trace" "$(python3 -c 'import json, sys; print(json.dumps([sys.argv[1], sys.argv[2]]))' \
  "$trace" "$table")"
capture clip-file-capture-history.json 0 -- 'Fix issue %c2!'

# --- the clip put in the draft as the star is typed (`|` marks the cursor) ---
two_lines=$'assertion failed: left == right\nat tests/cli/capture/clip.rs:88'
set_clip "two plain lines" "$two_lines"
expand clip-expand-bullets.json 'Fix issue %c*|'
expand clip-expand-children.json $'Fix issue %c*|\n- check CI\n  - twice'
expand clip-expand-unicode.json $'Fix é🧪 %c*|\n- détail'
expand clip-expand-crlf.json $'Fix issue %c*|\r\n- check CI'
expand clip-expand-slot.json $'Fix issue\n- %c*|\n- after'
expand clip-expand-file.json 'Fix issue %c!*|'
expand clip-expand-literal.json 'Fix a %c*| more words'
expand clip-expand-refused.json 'Fix %c %c*|'
set_clip "the path of \`shot.png\`" "$clip_dir/shot.png"
expand clip-expand-image.json 'Fix shot %c*|'
set_clip "three texts" 'newest' '["newest","ask bob @work","oldest"]'
expand clip-expand-history.json 'Fix issue %c3*|'
set_clip "nothing" ''
expand clip-expand-empty.json 'Fix nothing %c*|'
complete clip-expand-menu.json 'Fix issue %c'
complete clip-expand-menu-star.json 'Fix issue %c*'
bob capture-parse --format json -- "Fix issue"$'\n'"- ${two_lines/$'\n'/$'\n'- }" > "$scratch_root/raw.json"
persist clip-expand-parse-bullets.json
record clip-expand-parse-bullets.json "capture-parse" "Fix issue"$'\n'"- ${two_lines/$'\n'/$'\n'- }" "-"

commit="${BOB_COMMIT:-$(git -C "${BOB_CLI_DIR:-$repo_root}" rev-parse HEAD)}"
if [[ -z "${BOB_COMMIT:-}" && -z "${BOB_CLI_DIR:-}" ]]; then
  commit="unknown (set BOB_CLI_DIR or BOB_COMMIT)"
fi
{
  cat <<EOF
# Clip modifier fixtures

Regenerate with:

\`\`\`bash
BOB_BIN=/path/to/bob BOB_CLI_DIR=/path/to/bob-cli Scripts/generate-clip-fixtures.sh
\`\`\`

Generated from bob-cli commit \`$commit\` (grammar $grammar).

- Bob's replies are stored unchanged. Every capture is a dry run over a scratch
  vault, with the clock at 2026-10-30 14:15:00 and \`TZ=UTC0\`.
- The clipboard is mocked, so the real pasteboard is never read. \`-\` means the
  command does not read it.
- Saved clips come from \`bob capture-rewrite --expand-clip\` and are dated
  2026-10-30 14:02:00 UTC. The image's source,
  \`$clip_dir/shot.png\`, exists only while the script runs.
- \`$missing_token\` was never saved.

EOF
  cat "$manifest"
} > "$fixtures/clip-fixtures-README.md"
