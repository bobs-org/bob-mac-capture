#!/usr/bin/env bash
# Record what `bob templates` says about the same templates while their tasks are
# missing, partly there, and all there, and how it refuses. The vault and its
# config are throwaways.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch="$(mktemp -d "${TMPDIR:-/tmp}/bob-mac-capture-task-template-fixture.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
fixtures="$repo_root/Tests/Fixtures/task-templates"
mkdir -p "$scratch/vault" "$fixtures"

cat >"$scratch/bob.yml" <<'YAML'
task_templates:
  - id: day-summary
    name: Day summary
    key: d
    draft: |
      Summarize {yesterday} ^day-{yesterday}

      @@gtd_daily
  - id: week-review
    name: Week review
    key: w
    draft: |
      Summarize {last-week.sunday} ^day-{last-week.sunday}

      Draft the {last-week} review ^week-{last-week} ~^day-{last-week.sunday}|"starts after"

      @@gtd_daily
  - id: walk
    name: Take a walk
    draft: Take a walk @health
  - id: rent
    name: Rent
    key: p
    draft: Pay ^rent @home
YAML
printf 'task_templates: walk\n' >"$scratch/broken.yml"

# Writes the note with the tasks whose lines are given.
write_note() {
  printf -- '---\ntype: "[[area]]"\n---\n## Tasks\n' >"$scratch/vault/gtd_daily.md"
  printf -- '- [ ] #task %s\n' "$@" >>"$scratch/vault/gtd_daily.md"
}

# record FILE STATUS ARGS...
record() {
  local file="$1" expected="$2" status=0
  shift 2
  env -i HOME="$scratch" PATH="/usr/bin:/bin" BOB_NOW="2026-12-28T10:00:00" \
    BOB_CONFIG_FILE="${config:-$scratch/bob.yml}" \
    "$bob_bin" templates "$@" --format json --bob-dir "$scratch/vault" \
    >"$fixtures/$file" || status=$?
  if [[ "$status" != "$expected" ]]; then
    echo "bob templates $*: exit $status, expected $expected" >&2
    exit 1
  fi
  python3 - "$fixtures/$file" "$scratch" <<'PY'
import sys

path, scratch = sys.argv[1:]
with open(path) as file:
    text = file.read()
with open(path, "w") as file:
    file.write(text.replace(scratch, "/scratch"))
PY
}

write_note "Water the plants"
record show-day-ready.json 0 show day-summary
record show-ready.json 0 show week-review
record show-refused.json 1 show rent
record show-unknown.json 2 show nope
config="$scratch/broken.yml" record list-config-invalid.json 1 list

write_note "Summarize 2026-12-27 ^day-2026-12-27"
record list.json 0 list
record show-partial.json 0 show week-review

write_note "Summarize 2026-12-27 ^day-2026-12-27" "Draft the 2026-W52 review ^week-2026-W52"
record show-added.json 0 show week-review
