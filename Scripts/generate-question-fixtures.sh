#!/usr/bin/env bash
# Record Bob's answers to a draft that finishes a question: what is missing and
# the edit that adds it, the refusal, the filed answer, and the root menu. Two
# more drafts finish a question beside a new task, and a task that is no question.
# The rest close a question without a record, and one that Bob refuses.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-question-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-question-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache" \
  "$vault/.obsidian/plugins/obsidian-tasks-plugin"

cat > "$scratch_root/bob.yml" <<'YAML'
questions:
  type: QUESTION
  album: question
types:
  QUESTION: auto
YAML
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
cat > "$vault/root.md" <<'MD'
---
type: "[[root]]"
---
MD
cat > "$vault/home.md" <<'MD'
---
parent: "[[root]]"
type: "[[area]]"
---
# Home

## Tasks

- [ ] #task Take out the trash [created:: 2026-12-20] ^trash
MD
cat > "$vault/dev.md" <<'MD'
---
parent: "[[root]]"
type: "[[area]]"
---
# Dev

## Tasks

- [ ] #task Which port? [type:: QUESTION] [created:: 2026-12-20] ^port
- [/] #task How do I pair? [type:: QUESTION] [created:: 2026-12-19] ^pair
	- 🅰️ **ANSWER:** *2026-12-21 08:00* — Run `bob pair`.
		- Pairing is per device.
MD
cat > "$vault/gateway.md" <<'MD'
---
parent: "[[dev]]"
type: "[[project]]"
root: true
---
# Gateway
MD
cat > "$vault/inbox.md" <<'MD'
---
parent: "[[root]]"
type: "[[area]]"
---
# Inbox
MD
cat > "$vault/mac_inbox.md" <<'MD'
---
parent: "[[inbox]]"
type: "[[area]]"
---
# Mac Inbox

## Tasks

- [ ] #task Is the disk full? [type:: QUESTION] [created:: 2026-12-18] ^disk
	- 🅰️ **ANSWER:** *2026-12-21 08:00* — No, half is free.
- [ ] #task Who has the key? [type:: QUESTION] [created:: 2026-12-18] ^key
MD
cat > "$vault/question.md" <<'MD'
---
parent: "[[root]]"
type: "[[album]]"
title: Questions
emoji: ❓
record:
  noun: question
  label: Question
  dated_notes: true
  fields:
    root:
      label: Root
      description: The area or root project this question belongs to.
      values: root
      required: true
    ask:
      label: Ask
      required: true
    answer:
      label: Answer
index_facets:
  - answer
---

## Records

> [!records] 0 questions
MD
printf '## Pomodoros\n\n- [ ] Current (0900-0930)\n' > "$vault/day.md"

bob() {
  env -i \
    PATH="$PATH" \
    HOME="$scratch_root" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_CONFIG_FILE="$scratch_root/bob.yml" \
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
  bob "$@" > "$scratch_root/out.json" || status=$?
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

capture=(capture --format json --no-clip)
filled=$'!dev:port\n- answer:: Port 8080.\n- Only on the tailnet.'
menu=$'!mac_inbox:disk\n- root:: '
mixed=$'Buy milk\n\n!dev:pair'
decline_bare=$'!dev:port\n- record:: no'
# Where Bob's own edit puts the bullet.
decline_typed=$'!dev:port\n- answer:: Port 8080.\n- record:: no\n- Only on the tailnet.'
decline_unread=$'!dev:pair\n- record:: no'
decline_inbox=$'!mac_inbox:disk\n- record:: no'

record question-missing 0 "${capture[@]}" --dry-run -- '!dev:port'
record question-blank 0 "${capture[@]}" --dry-run -- $'!dev:port\n- answer:: '
record question-root-missing 0 "${capture[@]}" --dry-run -- '!mac_inbox:disk'
record question-both-missing 0 "${capture[@]}" --dry-run -- '!mac_inbox:key'
record question-batch 0 "${capture[@]}" --dry-run -- $'!dev:port\n\n!dev:pair'
record question-root-parse 0 capture-parse --format json -- "$menu"
record question-root-menu 0 capture-complete --format json --cursor "${#menu}" -- "$menu"
record question-required 1 "${capture[@]}" -- '!dev:port'
record question-ready 0 "${capture[@]}" --dry-run -- "$filled"
# The task already holds this answer, so the draft files it without writing it.
record question-unread 0 "${capture[@]}" --dry-run -- '!dev:pair'
record question-unread-parse 0 capture-parse --format json -- '!dev:pair'
record question-ready-parse 0 capture-parse --format json -- "$filled"
record question-mixed 0 "${capture[@]}" --dry-run -- "$mixed"
record question-mixed-parse 0 capture-parse --format json -- "$mixed"
record question-ordinary 0 "${capture[@]}" --dry-run -- '!home:trash'
record question-ordinary-parse 0 capture-parse --format json -- '!home:trash'
# Without a record: no answer, one the draft wrote, one the task held already.
record question-declined-bare 0 "${capture[@]}" --dry-run -- "$decline_bare"
record question-declined-bare-parse 0 capture-parse --format json -- "$decline_bare"
record question-declined-typed 0 "${capture[@]}" --dry-run -- "$decline_typed"
record question-declined-typed-parse 0 capture-parse --format json -- "$decline_typed"
record question-declined-unread 0 "${capture[@]}" --dry-run -- "$decline_unread"
record question-declined-unread-parse 0 capture-parse --format json -- "$decline_unread"
record question-declined-inbox 0 "${capture[@]}" --dry-run -- "$decline_inbox"
record question-declined-inbox-parse 0 capture-parse --format json -- "$decline_inbox"
record question-written 0 "${capture[@]}" -- "$filled"
grep -q '^answer: "Port 8080."$' "$vault/question/which_port.md"
record question-declined-written 0 "${capture[@]}" -- "$decline_unread"
grep -q 'no record$' "$vault/dev.md"
# Filed but still open, so Bob refuses to decline it.
bob questions file mac_inbox:disk --root dev > /dev/null
record question-decline-refused 0 "${capture[@]}" --dry-run -- "$decline_inbox"

echo "wrote question-*.json"
