#!/usr/bin/env bash
# Record `%sase:auto` replies (grammar 69, capacity pacing on) from a real bob
# without consulting the user's config, vault, or machines.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${BOB_BIN:?Set BOB_BIN to a grammar-69 bob executable}"
: "${BOB_CLI_DIR:?Set BOB_CLI_DIR to the matching bob-cli checkout}"
version="$("$BOB_BIN" --version)"
[[ "$version" =~ [.+]g([0-9a-f]+)$ ]] || { echo "Expected a clean git build of bob" >&2; exit 1; }
commit="$(git -C "$BOB_CLI_DIR" rev-parse --verify "${BASH_REMATCH[1]}^{commit}")"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/bob-auto-fixtures.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/vault/2026" "$scratch/state/bob-cli/agents" "$scratch/out"
cat > "$scratch/config.yml" <<'YML'
agents:
  writer: athena
  capacity_pacing: true
  machines:
    - name: athena
      label: home server
      color: blue
      gateway_url: https://athena.example
    - name: apollo
      label: rendezvous server
      color: orange
      gateway_url: https://apollo.example
    - name: hypnos
      label: laptop
      color: violet
      gateway_url: https://hypnos.example
      capacity_pacing: false
YML
cat > "$scratch/vault/2026/20261231.md" <<'MD'
## Pomodoros
- [ ] () — Review
  - [[work#^plain]]
  - [[work#^routed]]
MD
cat > "$scratch/vault/work.md" <<'MD'
---
type: "[[area]]"
---

## Tasks
- [ ] #task Review draft ^plain
- [ ] #task Review copy ^routed
	```sase @athena
	+demo #plan
	```
MD

python3 - "$BOB_BIN" "$scratch" <<'PY'
import json
import os
from pathlib import Path
import subprocess
import sys

bob, root = sys.argv[1], Path(sys.argv[2]).resolve()


def reading(name, limit, free, queued):
    return {
        "name": name, "gateway_url": f"https://{name}.example", "last_error": None,
        "last_good": {
            "as_of": "2026-12-31T08:59:00Z", "state": "ok", "limit": limit,
            "used": limit - free, "free": free, "room": free, "queued": queued,
            "warnings": []},
    }


(root / "state/bob-cli/agents/capacity.json").write_text(json.dumps({
    "cache_version": 1, "generation": 1, "fetched_at": "2026-12-31T08:59:00Z",
    "machines": [reading("athena", 32, 7, 7), reading("apollo", 20, 8, 3),
                 reading("hypnos", 4, 4, 0)]}))
env = dict(PATH=os.environ["PATH"], HOME=str(root), TZ="UTC0",
           BOB_CONFIG_FILE=str(root / "config.yml"), BOB_DIR=str(root / "vault"),
           XDG_STATE_HOME=str(root / "state"), BOB_AGENTS_CURL="/bin/false",
           BOB_NOW="2026-12-31 09:00:00")
index = []


def record(kind, name, marked):
    """One reply. `|` marks the caret, which otherwise sits at the end."""
    before, _, after = marked.partition("|")
    draft, cursor = before + after, len(before.encode())
    at = ["--cursor", str(cursor)]
    command = {
        "parse": ["capture-parse"],
        "complete": ["capture-complete", *at],
        "rewrite": ["capture-rewrite", *at],
        "preview": ["capture", "--dry-run", "--no-clip"],
    }[kind]
    result = subprocess.run([bob, *command, "-f", "json", "--", draft], env=env,
                            stdout=subprocess.PIPE)
    if result.returncode:
        sys.exit(f"{kind} {draft!r} failed: {result.stdout.decode()}")
    value = json.loads(result.stdout)
    if kind in ("parse", "complete") and value.get("grammar") != 69:
        sys.exit(f"Expected capture grammar 69, got {value.get('grammar')}")
    (root / "out" / f"{kind}-{name}.json").write_bytes(
        result.stdout.replace(bytes(root), b"/tmp/bob-auto-fixtures"))
    key = draft.replace("\r", "\\r").replace("\n", "\\n")
    place = str(cursor) if kind in ("complete", "rewrite") else "-"
    index.append("\t".join((kind, place, f"{kind}-{name}", key)))
    return value


def expect(condition, message):
    if not condition:
        sys.exit(message)


# Stem, draft, and the replies to record: `p` parse, `c` complete, `r` rewrite,
# `d` dry run.
note = "\n- detail"
line = "\n  %sase:"
drafts = [
    # A new task, by `%o:a`.
    ("tag-sigil", "Fix it %o:", "pc"),
    ("tag-a", "Fix it %o:a", "pc"),
    ("tag-agent", "Fix it %o:agent", "pd"),
    ("tag-menu", "Fix it %o:agent" + line, "pc"),
    ("tag-auto", "Fix it %o:agent" + line + "auto ", "pd"),
    ("tag-apollo", "Fix it %o:agent" + line + "apollo ", "pd"),
    ("tag-plan", "Fix it %o:agent" + line + "auto #plan", "pd"),
    # A new task, by `%sa`: at the end, above a note, as a bullet, and with a
    # space or a CRLF already there.
    ("new-s", "Fix it %s", "pc"),
    ("new-sa", "Fix it %sa", "pr"),
    ("new-menu", "Fix it " + line, "pc"),
    ("new-auto", "Fix it " + line + "auto ", "pd"),
    ("new-clear", "Fix it " + line[:-1] + "!", "p"),
    ("note-sa", "Fix it %sa|" + note, "pr"),
    ("note-menu", "Fix it " + line + "|" + note, "pc"),
    ("note-auto", "Fix it " + line + "auto |" + note, "pd"),
    ("space-sa", "Fix it %sa| " + note, "pr"),
    ("space-menu", "Fix it " + line + "| " + note, "pc"),
    ("bullet-sa", "Fix it\n- %sa", "pr"),
    ("bullet-menu", "Fix it" + line, "pc"),
    ("bullet-auto", "Fix it" + line + "auto ", "pd"),
    ("crlf-sa", "Fix it %sa|\r\n- detail", "pr"),
]
# Recipe text typed after the fill, one key at a time.
for stem, head in (("tag", "Fix it %o:agent"), ("new", "Fix it ")):
    for typed in ("g", "ge", "gen", "get", "get ", "get t", "s", "se", "#"):
        name = typed.replace(" ", "_").replace("#", "hash")
        drafts.append((f"{stem}-auto-{name}", head + line + "auto " + typed, "p"))
# The same keys on a task with no recipe and on one that stores a recipe.
for task in ("plain", "routed"):
    head = f"@work+{task}"
    drafts += [
        (f"{task}", head, "pd"),
        (f"{task}-space", head + " ", "pd"),
        (f"{task}-percent", head + " %", "p"),
        (f"{task}-s", head + " %s", "pc"),
        (f"{task}-sa", head + " %sa", "pr"),
        (f"{task}-menu", head + " " + line, "pc"),
        (f"{task}-auto", head + " " + line + "auto ", "pd"),
        (f"{task}-tag-sigil", head + " %o:", "pc"),
        (f"{task}-tag-a", head + " %o:a", "pc"),
        (f"{task}-tag-agent", head + " %o:agent", "pd"),
        (f"{task}-tag-menu", head + " %o:agent" + line, "pc"),
        (f"{task}-tag-auto", head + " %o:agent" + line + "auto ", "pd"),
    ]
replies = {}
for name, draft, kinds in drafts:
    for key, kind in (("p", "parse"), ("c", "complete"), ("r", "rewrite"), ("d", "preview")):
        if key in kinds:
            replies[kind, name] = record(kind, name, draft)

fill = replies["complete", "tag-a"]["auto_apply"]["lead"].get("fill")
expect(fill == {"insert_at": 24, "text": "auto ", "cursor_after": 29}, f"tag fill: {fill}")
for name, text, required in (
    ("new-sa", "auto ", None), ("note-sa", "auto ", None), ("bullet-sa", "auto ", None),
    ("crlf-sa", "auto ", None), ("space-sa", "auto", None),
    ("plain-sa", "auto ", "absent"), ("routed-sa", "auto ", "absent"),
):
    fill = replies["rewrite", name].get("fill") or {}
    expect(fill.get("text") == text, f"{name} fill: {fill}")
    expect(fill.get("requires", {}).get("existing_sase_block") == required, f"{name}: {fill}")
pick = replies["preview", "tag-auto"]
expect(pick["machine"] == "apollo" and pick["machine_pick"]["summary"] == "auto · 40% free",
       f"expected a pick: {pick}")
row = replies["complete", "tag-menu"]["candidates"][-1]
expect(row["name"] == "auto" and "hue" not in row, f"expected a neutral auto row: {row}")
(root / "out/index.tsv").write_text("\n".join(index) + "\n")
PY

out=Tests/Fixtures/sase-auto
mkdir -p "$out"
rm -f "$out"/*.json "$out"/index.tsv
cp "$scratch"/out/*.json "$scratch"/out/index.tsv "$out/"
cat > "$out/README.md" <<EOF
# \`%sase:auto\` fixtures

Recorded with $version (bob-cli commit \`$commit\`, grammar 69) and capacity
pacing on. \`athena\` is the default and has 7 of 32 units free. \`apollo\` has 8 of
20, so Bob picks it. \`hypnos\` is free but excluded. Each file is one complete
Bob reply; only the scratch root is normalized.

Set \`BOB_BIN\` to that executable and \`BOB_CLI_DIR\` to a checkout containing
its commit, then run \`Scripts/generate-sase-auto-fixtures.sh\`. It makes a
scratch vault, config, clock, and capacity cache, and never uses the network. In
the work note \`plain\` has no recipe and \`routed\` stores one on \`athena\`.

\`index.tsv\` maps each command, cursor, and draft to its file. \`fake-bob\` reads
it when \`FAKE_BOB_SASE_AUTO\` is set.
EOF
