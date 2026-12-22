#!/usr/bin/env bash
# Record Bob's recipe contract without consulting the user's config or vault.
# A grammar-53 bob records Tests/Fixtures/sase-block, kept as older-Bob coverage.
# A grammar-54 bob records the `%sa` shortcut in Tests/Fixtures/sase-shortcut.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${BOB_BIN:?Set BOB_BIN to a grammar-53 or grammar-54 bob executable}"
: "${BOB_CLI_DIR:?Set BOB_CLI_DIR to the matching bob-cli checkout}"
version="$("$BOB_BIN" --version)"
[[ "$version" =~ \.g([0-9a-f]+)$ ]] || { echo "Expected a git build of bob" >&2; exit 1; }
commit="$(git -C "$BOB_CLI_DIR" rev-parse --verify "${BASH_REMATCH[1]}^{commit}")"
scratch="$(mktemp -d /tmp/bob-sase-fixtures.XXXXXX)"
trap 'rm -rf -- "$scratch"' EXIT
grammar="$(env -i PATH="$PATH" HOME="$scratch" BOB_DIR="$scratch" BOB_CONFIG_FILE=/dev/null \
  "$BOB_BIN" capture-parse -f json -- x | python3 -c 'import json, sys; print(json.load(sys.stdin)["grammar"])')"

if [[ "$grammar" == 54 ]]; then
  mkdir -p "$scratch/vault" "$scratch/out"
  : > "$scratch/one.yml"
  cat > "$scratch/two.yml" <<'YML'
agents:
  writer: athena
  machines:
    - name: athena
      label: home server
      color: blue
    - name: apollo
      label: rendezvous server
      color: orange
YML
  python3 - "$BOB_BIN" "$scratch" <<'PY'
import json
import os
from pathlib import Path
import subprocess
import sys

bob, root = sys.argv[1], Path(sys.argv[2]).resolve()
HEAD = "Fix @work:demo %o:agent "
NOTE = "\n- detail"

def record(config, kind, name, draft):
    # `|` marks the caret. Bob takes it as a UTF-8 offset, before the note.
    before, after = draft.split("|")
    cursor = len(before.encode())
    command = ["capture-parse"] if kind == "parse" else [f"capture-{kind}", "--cursor", str(cursor)]
    env = dict(PATH=os.environ["PATH"], HOME=str(root), TZ="UTC0",
               BOB_CONFIG_FILE=str(root/f"{config}.yml"), BOB_DIR=str(root/"vault"),
               BOB_NOW="2026-12-22 09:00:00")
    result = subprocess.run([bob, *command, "-f", "json", "--", before + after], env=env,
                            stdout=subprocess.PIPE)
    if result.returncode:
        sys.exit(f"{kind} {draft!r} failed: {result.stdout.decode()}")
    (root/"out"/f"{config}-{kind}-{name}.json").write_bytes(
        result.stdout.replace(bytes(root), b"/tmp/bob-sase-fixtures"))
    return json.loads(result.stdout), cursor

def expansion(config, name, draft, inserted, moved):
    value, cursor = record(config, "rewrite", name, draft)
    expected = [{"range": {"start": cursor, "end": cursor}, "replacement": inserted}]
    if (value.get("rule"), value["edits"], value["cursor"]) != (
            "expand_sase_directive", expected, cursor + moved):
        sys.exit(f"unexpected {config} rewrite of {draft!r}: {value}")

for config, inserted, moved in [("one", "se: ", 4), ("two", "se:", 3)]:
    expansion(config, "note", HEAD + "%sa|" + NOTE, inserted, moved)
    expansion(config, "crlf", HEAD + "%sa|\r\n- detail", inserted, moved)
    expansion(config, "unicode", "Fix é🧪 @work:demo %sa|\n- détail", inserted, moved)
expansion("one", "space", HEAD + "%sa| " + NOTE, "se:", 4)
expansion("two", "space", HEAD + "%sa| " + NOTE, "se:", 3)
for name, draft in {
    "two-spaces": HEAD + "%sa|  " + NOTE,
    "mid-token": HEAD + "%sa|se" + NOTE,
    "open-route": "Fix @ %sa|",
    "open-task": "@work+ %sa|",
}.items():
    value, _ = record("one", "rewrite", f"decline-{name}", draft)
    if value["changed"] or value["edits"]:
        sys.exit(f"expected no expansion of {draft!r}: {value}")

record("one", "complete", "schedule", HEAD + "%s|" + NOTE)
record("one", "parse", "schedule", HEAD + "%s|" + NOTE)
for name, tail in {"empty": "", "s": "s", "search": "search", "plan": "#plan"}.items():
    record("one", "parse", name, HEAD + f"%sase: {tail}|" + NOTE)
record("one", "parse", "clear", HEAD + "%sase!|" + NOTE)
for name, draft in {"slot": "%sase:|", "slot-space": "%sase:| "}.items():
    record("two", "parse", name, HEAD + draft + NOTE)
    value, _ = record("two", "complete", name, HEAD + draft + NOTE)
    if value.get("context") != "sase_machine":
        sys.exit(f"expected the MACHINE menu for {draft!r}: {value}")
value, _ = record("two", "rewrite", "slot-space-hash", HEAD + "%sase:#| " + NOTE)
if value.get("rule") != "space_sase_recipe":
    sys.exit(f"expected one Space before the recipe: {value}")
PY
  out=Tests/Fixtures/sase-shortcut
  mkdir -p "$out"
  cp "$scratch"/out/*.json "$out/"
  cat > "$out/README.md" <<EOF
# SASE shortcut fixtures

Recorded with $version (bob-cli commit \`$commit\`, grammar 54).
\`one-\` files use an empty config. \`two-\` files use two synthetic machines.
Each draft keeps a note line after the caret, so every offset is an explicit
UTF-8 cursor in the middle of the text. Only the scratch root is normalized.

Set \`BOB_BIN\` to that executable and \`BOB_CLI_DIR\` to a checkout containing
its commit, then run \`Scripts/generate-sase-block-fixtures.sh\`. The script
stops if a reply differs from the three expansions or the refusals it names.
EOF
  exit
fi
[[ "$grammar" == 53 ]] || { echo "Expected capture grammar 53 or 54, got $grammar" >&2; exit 1; }
git -C "$BOB_CLI_DIR" show "$commit:tests/fixtures/capture_sase/parse.json" > "$scratch/parse.json"
mkdir -p "$scratch/vault/2026"
: > "$scratch/config.yml"
cat > "$scratch/vault/2026/20261215.md" <<'MD'
## Pomodoros
- [ ] () — Review
  - [[work#^preview]]
  - [[work#^absent]]
  - [[work#^invalid]]
MD
cat > "$scratch/vault/work.md" <<'MD'
---
type: "[[area]]"
---

## Tasks
- [ ] #task Review draft ^preview
	```sase
	+demo #plan
	```
- [ ] #task Review copy ^absent
- [ ] #task Review duplicates ^invalid
	```sase
	+demo
	```
	```sase
	#plan
	```
MD

python3 - "$BOB_BIN" "$scratch" <<'PY'
import json
import os
from pathlib import Path
import subprocess
import sys

bob, root = sys.argv[1], Path(sys.argv[2]).resolve()
env = dict(PATH=os.environ["PATH"], HOME=str(root), TZ="UTC0",
           BOB_CONFIG_FILE=str(root/"config.yml"), BOB_DIR=str(root/"vault"),
           BOB_NOW="2026-12-15 09:00:00")

def record(name, draft, preview=False):
    command = ["capture", "--dry-run", "--no-clip"] if preview else ["capture-parse"]
    result = subprocess.run([bob, *command, "-f", "json", "--", draft], env=env, stdout=subprocess.PIPE)
    raw = result.stdout
    if result.returncode:
        sys.exit(f"{draft!r} failed: {raw.decode()}")
    value = json.loads(raw)
    if not preview and value.get("grammar") != 53:
        sys.exit("Expected capture grammar 53")
    kind = "preview" if preview else "parse"
    (root/f"{kind}-{name}.json").write_bytes(
        raw.replace(bytes(root), b"/tmp/bob-sase-fixtures")
    )

def record_rewrite(name, draft):
    command = [bob, "capture-rewrite", "--cursor", str(len(draft.encode())), "-f", "json", "--", draft]
    result = subprocess.run(command, env=env, stdout=subprocess.PIPE)
    if result.returncode:
        sys.exit(f"rewrite {draft!r} failed: {result.stdout.decode()}")
    value = json.loads(result.stdout)
    if value.get("rule") != "expand_sase_directive":
        sys.exit(f"expected expand_sase_directive for {draft!r}: {value}")
    (root/f"rewrite-{name}.json").write_bytes(
        result.stdout.replace(bytes(root), b"/tmp/bob-sase-fixtures")
    )

def record_complete(name, draft):
    command = [bob, "capture-complete", "--cursor", str(len(draft.encode())), "-f", "json", "--", draft]
    result = subprocess.run(command, env=env, stdout=subprocess.PIPE)
    if result.returncode:
        sys.exit(f"completion {draft!r} failed: {result.stdout.decode()}")
    value = json.loads(result.stdout)
    if not any(row.get("token") == "%sase:" for row in value.get("candidates", [])):
        sys.exit(f"expected a SASE recipe menu row for {draft!r}: {value}")
    (root/f"complete-{name}.json").write_bytes(
        result.stdout.replace(bytes(root), b"/tmp/bob-sase-fixtures")
    )

vectors = json.loads((root/"parse.json").read_bytes())
for name, vector in zip(["tail", "crlf", "unclosed"], vectors, strict=True):
    record(name, vector["input"])
record("two-items", "@work Fix %sase: #plan\n\n@work Second\n```sase\n+demo\n```")
record("screenshot-empty", "@work+preview %o:agent %sase:")
record("directive-menu", "@work+preview %o:agent %")
record("shortcut-empty", "Fix @work:demo %o:agent %sase: ")
record("unfinished", "@work+preview %sase")
for name, draft in {
    "present": "@work+preview",
    "absent": "@work+absent",
    "invalid": "@work+invalid",
    "empty": "@work+preview %sase:",
    "replace": "@work+preview %sase: %m:@xlarge #plan",
    "agent": "@work+preview %o:agent %sase: #plan",
    "clear": "@work+preview %sase!",
}.items():
    record(name, draft)
    record(name, draft, preview=True)
record_rewrite("expand", "Fix @work:demo %o:agent %sa")
record_complete("agent", "@work+preview %o:agent %")
PY

out=Tests/Fixtures/sase-block
mkdir -p "$out"
cp "$scratch"/*.json "$out/"
cat > "$out/README.md" <<EOF
# SASE block fixtures

Recorded with $version (bob-cli commit \`$commit\`, grammar 53).
\`parse.json\` is the byte-for-byte upstream \`tests/fixtures/capture_sase/parse.json\`
at that commit. The other parses include the full Bob response. Preview files
are dry runs for the matching parse inputs. Only the scratch root is normalized.

Set \`BOB_BIN\` to that executable and \`BOB_CLI_DIR\` to a checkout containing
its commit, then run \`Scripts/generate-sase-block-fixtures.sh\`. The script
creates a scratch vault with a synthetic work note, a fixed clock and empty
config. The invalid target has two direct recipe fences.

\`rewrite-expand.json\` is Bob's \`%sa\` insertion, and \`complete-agent.json\` is
the CAPTURE AS menu after \`%o:agent\` on a plus target. \`parse-directive-menu.json\`
is the parse of that same trailing \`%\`. The screenshot parse fixtures carry the
directive marker and recipe payload spans used by the Mac editor presentation tests.
EOF
