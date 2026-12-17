#!/usr/bin/env bash
# Record Took `past_record` offers and `-T` receipts from a built Bob.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-took-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-took-fixture"
fixtures="$repo_root/Tests/Fixtures"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache"
: > "$scratch_root/config.yml"

TASK='- [ ] Read Claude reset support request #task ^task
'
OFF_TASK='- [ ] Read Claude reset support request #task #off ^task
'

SIMPLE_DAY='## Pomodoros

- [x] (**1345-1355** [t:: 10m]) — FIX
  - ~~[[sase#^fix-stranded-escalate]]~~
- [ ] () — READ
  - [[dev#^task]]
'

RICH_DAY='## Pomodoros

- [x] (**1200-1230** [t:: 30m]) — FIX
  - ~~[[sase#^a]]~~
- [x] (**1345-1355** [t:: 10m]) — FIX
  - ~~[[sase#^b]]~~
- [x] (**1400-1450** [t:: 50m]) — MEET
  - ~~[[sase#^c]]~~
- [ ] () — READ
  - [[dev#^task]]

## Gaps

- **1245** ◦ lunch
'

ERASE_DAY='## Pomodoros

- [x] (**1200-1230** [t:: 30m]) — FIX
  - ~~[[sase#^a]]~~
- [x] (**1410-1455** [t:: 45m]) — MEET
  - ~~[[sase#^c]]~~
- [ ] () — READ
  - [[dev#^task]]
'

RUNNING_DAY='## Pomodoros
- [ ] (**1400-1430**) — CAPTURE
  - [[sase#^other]]
- [ ] () — READ
  - [[dev#^task]]
'

write_toggle_task_settings() {
  local vault="$1"
  mkdir -p "$vault/.obsidian/plugins/obsidian-tasks-plugin"
  cat > "$vault/.obsidian/plugins/obsidian-tasks-plugin/data.json" <<'EOF'
{
  "globalFilter": "#task",
  "statusSettings": {
    "coreStatuses": [
      {"symbol":" ","name":"Ready","type":"TODO"},
      {"symbol":"x","name":"Done","type":"DONE"}
    ],
    "customStatuses": [
      {"symbol":"*","name":"Next","type":"ON_HOLD"},
      {"symbol":"?","name":"Blocked","type":"TODO"},
      {"symbol":"/","name":"In Progress","type":"IN_PROGRESS"},
      {"symbol":"-","name":"Canceled","type":"CANCELLED"}
    ]
  }
}
EOF
}

offer_vault() {
  local vault="$1"
  local task="$2"
  local day_body="$3"
  mkdir -p "$vault/2026"
  write_toggle_task_settings "$vault"
  printf '%s' "$task" > "$vault/dev.md"
  printf '%s' "$day_body" > "$vault/2026/20261216.md"
}

bob() {
  local vault="$1"
  shift
  env -i \
    PATH="$PATH" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_CONFIG_FILE="$scratch_root/config.yml" \
    BOB_DIR="$vault" \
    BOB_DAY_FILE="$vault/2026/20261216.md" \
    BOB_NOW="2026-12-16 14:53:00" \
    TZ="UTC0" \
    NO_COLOR="1" \
    "$bob_bin" capture -b "$vault" --no-clip --format json "$@"
}

persist() {
  python3 - "$1" "$scratch_root" "$stable_root" "$fixtures/$2" <<'PY'
import pathlib
import sys

source, scratch_root, stable_root, destination = sys.argv[1:]
text = pathlib.Path(source).read_text().replace(scratch_root, stable_root)
pathlib.Path(destination).write_text(text)
PY
}

offer_vault "$scratch_root/vault-clean" "$TASK" "$SIMPLE_DAY"
bob "$scratch_root/vault-clean" --dry-run -- '!dev:task' \
  > "$scratch_root/took-offer-clean.json"

offer_vault "$scratch_root/vault-off" "$OFF_TASK" "$SIMPLE_DAY"
bob "$scratch_root/vault-off" --dry-run -- '!dev:task' \
  > "$scratch_root/took-offer-off-clock.json"

offer_vault "$scratch_root/vault-annotated" "$TASK" "$RICH_DAY"
bob "$scratch_root/vault-annotated" --dry-run -- '!dev:task' \
  > "$scratch_root/took-offer-annotated-gap.json"

offer_vault "$scratch_root/vault-trim" "$TASK" "$RICH_DAY"
bob "$scratch_root/vault-trim" --dry-run -- '!dev:task' \
  > "$scratch_root/took-offer-trim.json"

offer_vault "$scratch_root/vault-refusal" "$TASK" "$ERASE_DAY"
bob "$scratch_root/vault-refusal" --dry-run -- '!dev:task' \
  > "$scratch_root/took-offer-refusal.json"

offer_vault "$scratch_root/vault-running" "$TASK" "$RUNNING_DAY"
printf '%s\n' '- [*] #task Other live ^other' > "$scratch_root/vault-running/sase.md"
bob "$scratch_root/vault-running" --dry-run -- '!dev:task' \
  > "$scratch_root/took-offer-running-session.json"

offer_vault "$scratch_root/vault-mixed" "$TASK" "$SIMPLE_DAY"
bob "$scratch_root/vault-mixed" --dry-run -- $'Buy milk\n\n!dev:task' \
  > "$scratch_root/took-offer-mixed-batch.json"

offer_vault "$scratch_root/vault-recorded" "$TASK" "$SIMPLE_DAY"
bob "$scratch_root/vault-recorded" --dry-run -T 1 -- '!dev:task' \
  > "$scratch_root/took-receipt-recorded.json"

offer_vault "$scratch_root/vault-zero" "$TASK" "$SIMPLE_DAY"
bob "$scratch_root/vault-zero" --dry-run -T 0 -- '!dev:task' \
  > "$scratch_root/took-receipt-zero.json"

python3 - "$scratch_root" <<'PY'
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])


def load(name):
    return json.loads((root / name).read_text())


def options(offer):
    slots = offer.get("slots") or []
    return [option for slot in slots for option in slot.get("options") or []]


def items(value):
    captures = value.get("captures") or []
    return captures or [value]


clean = load("took-offer-clean.json")
offer = clean["past_record"]
assert offer["supported"] is True, clean
assert offer["eligible"] is True, offer
assert offer["default"]["answer"] == "1", offer
assert offer["clock"] == "on", offer
assert clean["kind"] == "task_complete", clean
assert clean["task_complete"]["action"] == "completed", clean

off_clock = load("took-offer-off-clock.json")["past_record"]
assert off_clock["eligible"] is True, off_clock
assert off_clock["clock"] == "off", off_clock

annotated = load("took-offer-annotated-gap.json")["past_record"]
assert any((slot.get("gap") or {}).get("note") for slot in annotated.get("slots") or []), annotated

trim = load("took-offer-trim.json")["past_record"]
trimmed = next(option for option in options(trim) if option.get("verdict") == "trim")
assert trimmed.get("answer"), trimmed
assert trimmed.get("window"), trimmed
assert (trimmed.get("trim") or {}).get("name"), trimmed
assert (trimmed.get("trim") or {}).get("minutes", 0) > 0, trimmed

refusal = load("took-offer-refusal.json")["past_record"]
refused = next(option for option in options(refusal) if option.get("verdict") == "refuse")
assert "answer" not in refused, refused
assert "window" not in refused, refused
assert "manual" not in refused, refused

running = load("took-offer-running-session.json")["past_record"]
assert running["supported"] is True, running
assert running["eligible"] is False, running
assert running["reason"] == "running_session", running
assert "slots" not in running, running

mixed = load("took-offer-mixed-batch.json")
mixed_items = items(mixed)
assert len(mixed_items) > 1, mixed
completed = [
    item for item in mixed_items if (item.get("task_complete") or {}).get("action") == "completed"
]
assert len(completed) == 1, mixed
assert (completed[0].get("past_record") or mixed.get("past_record") or {}).get("eligible") is True, mixed

recorded = load("took-receipt-recorded.json")["took"]
assert recorded["answer"] == "1", recorded
assert recorded["outcome"] == "recorded", recorded
assert recorded["row"]["window"] == "1450-1455", recorded
assert recorded["row"]["minutes"] == 5, recorded
assert recorded["row"]["clock"] == "on", recorded

zero = load("took-receipt-zero.json")["took"]
assert zero["answer"] == "0", zero
assert zero["outcome"] == "skipped", zero
assert zero["disposition"] == "consumed", zero
assert "row" not in zero, zero
PY

persist "$scratch_root/took-offer-clean.json" took-offer-clean.json
persist "$scratch_root/took-offer-off-clock.json" took-offer-off-clock.json
persist "$scratch_root/took-offer-annotated-gap.json" took-offer-annotated-gap.json
persist "$scratch_root/took-offer-trim.json" took-offer-trim.json
persist "$scratch_root/took-offer-refusal.json" took-offer-refusal.json
persist "$scratch_root/took-offer-running-session.json" took-offer-running-session.json
persist "$scratch_root/took-offer-mixed-batch.json" took-offer-mixed-batch.json
persist "$scratch_root/took-receipt-recorded.json" took-receipt-recorded.json
persist "$scratch_root/took-receipt-zero.json" took-receipt-zero.json
