#!/usr/bin/env bash
# Record `bob agents capacity -r -f json` for made-up gateways, without reading the
# user's config, capacity cache, or machines. Nothing here uses the network.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${BOB_BIN:?Set BOB_BIN to a bob that sends free_percent and auto.stale_at}"
BOB_BIN="$(realpath "$BOB_BIN")"
out="$PWD/Tests/Fixtures/capacity"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/bob-capacity-fixtures.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT

# A gateway answers with the file named after its host. Without one it is down.
cat > "$scratch/gateway" <<'SH'
#!/bin/sh
for url in "$@"; do :; done
host="${url#https://}"
host="${host%%.*}"
[ -f "$GATEWAYS/$host" ] || exit 7
cat "$GATEWAYS/$host"
SH
chmod +x "$scratch/gateway"

# start <case>: an empty config, cache, and set of gateways.
start() {
    root="$scratch/$1"
    mkdir -p "$root/gateways" "$root/state"
    printf 'agents:\n' > "$root/config.yml"
}

# pacing_on, then `machines`, then one `machine` line for each.
pacing_on() { printf '  writer: athena\n  capacity_pacing: true\n' >> "$root/config.yml"; }
machines() { printf '  machines:\n' >> "$root/config.yml"; }

# machine <name> <label> <color> [excluded]
machine() {
    printf '    - {name: %s, label: %s, color: %s, gateway_url: "https://%s.example"%s}\n' \
        "$1" "$2" "$3" "$1" "${4:+, capacity_pacing: false}" >> "$root/config.yml"
}

# answers <name> <age> <state> <used> <limit> <free> <room> <queued>
answers() {
    printf '{"schema_version":1,"age_seconds":%s,"state":"%s","used":%s,"limit":%s,"free":%s,"room":%s,"queued":%s,"warnings":[]}\n200\n' \
        "${@:2}" > "$root/gateways/$1"
}

down() { rm -f "$root/gateways/$1"; }

# ask <now>: one fresh answer on stdout.
ask() {
    local reply
    reply="$(env -i PATH="$PATH" HOME="$root" TZ=UTC0 BOB_NOW="$1" GATEWAYS="$root/gateways" \
        BOB_CONFIG_FILE="$root/config.yml" XDG_STATE_HOME="$root/state" \
        BOB_AGENTS_CURL="$scratch/gateway" "$BOB_BIN" agents capacity -r -f json)" ||
        { echo "bob failed for $root: $reply" >&2; exit 1; }
    printf '%s\n' "$reply"
}

now=2026-12-28T20:40:06Z

start three
machines
machine athena "home server" blue
machine apollo "rendezvous server" orange
machine mac MacBook green
answers athena 6 ok 6.25 8 1.75 1 2
answers apollo 3 tight 4.25 5 0.75 0 0
answers mac 1 ok 0 2 2 2 0
ask "$now" > "$scratch/three.json"

start states
machines
machine blocked one red
machine over two violet
machine old three aqua
machine gone four yellow
answers gone 0 ok 3 8 5 5 0
ask 2026-12-28T20:30:06Z > /dev/null
answers blocked 2 blocked null null null null 1
answers over 2 over 6.5 5 -1.5 0 3
printf '{"error":"not_found"}\n404\n' > "$root/gateways/old"
down gone
ask "$now" > "$scratch/states.json"

# The three machines of every `auto` case. hypnos is idle and kept out of the pick.
auto_machines() {
    pacing_on
    machines
    machine athena "home server" blue
    machine apollo "rendezvous server" orange
    machine hypnos MacBook green excluded
    answers hypnos 2 ok 0 4 4 4 0
}

start auto
auto_machines
answers athena 6 ok 21 32 11 11 0
answers apollo 3 ok 13 20 7 7 0
ask "$now" > "$scratch/auto.json"

start auto-full
auto_machines
answers athena 6 full 32 32 0 0 7
answers apollo 3 full 20 20 0 0 3
ask "$now" > "$scratch/auto-full.json"

# athena's number is a minute old, and the check after it failed.
start auto-failed
auto_machines
answers athena 0 ok 13 32 19 19 0
answers apollo 0 ok 13 20 7 7 2
ask 2026-12-28T20:39:06Z > /dev/null
down athena
ask "$now" > "$scratch/auto-failed.json"

# Two machines were last seen four minutes ago, and hypnos never.
start auto-offline
auto_machines
down hypnos
answers athena 0 ok 21 32 11 11 0
answers apollo 0 ok 13 20 7 7 0
ask 2026-12-28T20:36:06Z > /dev/null
down athena
down apollo
ask "$now" > "$scratch/auto-offline.json"

python3 - "$scratch" <<'PY'
import json
from pathlib import Path
import sys

reports = {path.stem: json.loads(path.read_text()) for path in Path(sys.argv[1]).glob("*.json")}
picks = {name: (report.get("auto") or {}).get("reason") for name, report in reports.items()}
expected = {"three": None, "states": None, "auto": "room", "auto-full": "queue",
            "auto-failed": "room", "auto-offline": "unchecked"}
if picks != expected:
    sys.exit(f"expected {expected}, got {picks}")
if "stale_at" not in reports["auto"]["auto"]:
    sys.exit("this bob sends no auto.stale_at")
PY
cp "$scratch"/*.json "$out/"
