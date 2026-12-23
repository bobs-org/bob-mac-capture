#!/usr/bin/env bash
# Record Bob's answers to a draft that finishes a question: what is missing and
# the edit that adds it, the refusal, the filed answer, and the topic menu.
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
type: "[[area]]"
---
# Home
MD
cat > "$vault/dev.md" <<'MD'
---
type: "[[area]]"
---
# Dev

## Tasks

- [ ] #task Which port? [type:: QUESTION] [created:: 2026-12-20] ^port
- [/] #task How do I pair? [type:: QUESTION] [created:: 2026-12-19] ^pair
	- 🅰️ **ANSWER:** *2026-12-21 08:00* — Run `bob pair`.
		- Pairing is per device.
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
    topic:
      label: Topic
      always_sets: [area]
      values:
        house:
          label: 🏠 House
          description: Questions about the house.
          rules:
            set:
              area: "[[home]]"
        gateway:
          label: 📎 Gateway
          description: How devices reach Bob.
          rules:
            set:
              area: "[[dev]]"
      required: true
    area:
      label: Area
      values: area
      required: true
    ask:
      label: Ask
      required: true
    answer:
      label: Answer
walk_by: topic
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
filled=$'!dev:port\n- answer:: Port 8080.\n- Only on the tailnet.\n- topic:: gateway'
menu=$'!dev:pair\n- topic:: '

record question-missing 0 "${capture[@]}" --dry-run -- '!dev:port'
record question-blank 0 "${capture[@]}" --dry-run -- $'!dev:port\n- answer:: \n- topic:: gateway'
record question-topic-missing 0 "${capture[@]}" --dry-run -- '!dev:pair'
record question-batch 0 "${capture[@]}" --dry-run -- $'!dev:port\n\n!dev:pair'
record question-topic-parse 0 capture-parse --format json -- "$menu"
record question-topic-menu 0 capture-complete --format json --cursor "${#menu}" -- "$menu"
record question-required 1 "${capture[@]}" -- '!dev:port'
record question-ready 0 "${capture[@]}" --dry-run -- "$filled"
record question-written 0 "${capture[@]}" -- "$filled"
grep -q '^answer: "Port 8080."$' "$vault/question/which_port.md"

echo "wrote question-*.json"
