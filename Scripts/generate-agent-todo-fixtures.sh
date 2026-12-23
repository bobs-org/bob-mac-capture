#!/usr/bin/env bash
# Record Bob's `agent_todo` reports: a dry run, both refusals, a batch, and a
# draft that also closes an email task. The retries use the Mac's own flags.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-agent-todo-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-agent-todo-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin" "$vault/mail/2026"

cat > "$vault/.obsidian/plugins/obsidian-tasks-plugin/data.json" <<'JSON'
{
  "globalFilter": "#task",
  "statusSettings": {
    "coreStatuses": [
      {"symbol":" ","name":"Ready","type":"TODO"},
      {"symbol":"x","name":"Done","type":"DONE"}
    ],
    "customStatuses": [
      {"symbol":"*","name":"Next","type":"TODO"},
      {"symbol":"/","name":"In Progress","type":"IN_PROGRESS"},
      {"symbol":"?","name":"Blocked","type":"TODO"},
      {"symbol":"-","name":"Cancelled","type":"CANCELLED"}
    ]
  }
}
JSON
cat > "$vault/work.md" <<'MD'
---
type: area
---

# Work

- [ ] #task Ship it ^ship
  - TODO: pick a host
  - TODO(bryan): name it
- [ ] #task Tidy up ^tidy
MD
cat > "$vault/job.md" <<'MD'
---
type: area
---

# Job

- [ ] #task Reply to Ada about the offer [[mail/2026/ada]] ^yogi
MD
cat > "$vault/mail/2026/ada.md" <<'MD'
---
type: "[[mail]]"
content: untrusted-email
gmail_thread_id: 1a0b9eb2cc26ab96
title: Offer
who: Ada Lovelace
turn: yours
turn_since: 2026-12-20T09:00:00
gmail_url: https://mail.google.com/mail/u/0/#inbox/FMfcgzQhWTsNRgxMhQNwhZDfgqwXpPsx
---

# Offer
MD
printf '## Pomodoros\n\n- [ ] Current (0900-0930)\n' > "$vault/day.md"

bob() {
  env -i \
    PATH="$PATH" \
    HOME="$scratch_root" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_DIR="$vault" \
    BOB_DAY_FILE="$vault/day.md" \
    BOB_NOW="2026-12-22 09:30:00" \
    BOB_REF_JOBS_KICK=off \
    TZ="UTC0" \
    "$bob_bin" "$@"
}

# record NAME EXIT ARGS...: store one JSON answer and check its exit code.
record() {
  local name="$1" expected="$2" status=0
  shift 2
  bob capture --format json --no-clip "$@" > "$scratch_root/out.json" || status=$?
  if [[ "$status" != "$expected" ]]; then
    echo "$name: bob exited $status, expected $expected" >&2
    cat "$scratch_root/out.json" >&2
    exit 1
  fi
  python3 - "$scratch_root" "$stable_root" "$fixtures/$name.json" <<'PY'
import pathlib
import sys

scratch_root, stable_root, destination = sys.argv[1:]
text = pathlib.Path(scratch_root, "out.json").read_text()
pathlib.Path(destination).write_text(text.replace(scratch_root, stable_root))
PY
}

digest() {
  python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]]["digest"])' \
    "$scratch_root/out.json" "$1"
}

arm='@work+ship %o:agent'
batch=$'@work+ship %o:agent\n\n@work+tidy %o:agent'
both=$'!job:yogi\n\n@work+ship %o:agent'

record agent-todo-preview 0 --dry-run -- "$arm"
record agent-todo-required 1 -- "$arm"
record agent-todo-mismatch 1 --agent-todos 000000000000 -- "$arm"
record agent-todo-batch-preview 0 --dry-run -- "$batch"

# Bob asks about the email first, then about the TODOs, then writes.
record agent-todo-mail-first 1 -- "$both"
mail="$(digest mail_close)"
record agent-todo-after-mail 1 --mail-close "$mail" -- "$both"
todos="$(digest agent_todo)"
record agent-todo-both-written 0 --mail-close "$mail" --agent-todos "$todos" -- "$both"
grep -q '#agent' "$vault/work.md"

echo "wrote agent-todo-*.json"
