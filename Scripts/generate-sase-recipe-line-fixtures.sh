#!/usr/bin/env bash
# Record grammar-66 SASE recipe-line replies from a real bob binary without
# consulting the user's config or vault. Keeps the older grammar-53/54 fixtures
# in Tests/Fixtures/{sase-block,sase-shortcut,sase-machine} untouched.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${BOB_BIN:?Set BOB_BIN to a grammar-66 bob executable}"
[[ -x "$BOB_BIN" ]] || { echo "BOB_BIN is not executable: $BOB_BIN" >&2; exit 1; }
version="$("$BOB_BIN" --version)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/bob-sase-recipe-line.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT

grammar="$(env -i PATH="$PATH" HOME="$scratch" BOB_DIR="$scratch" BOB_CONFIG_FILE=/dev/null \
  "$BOB_BIN" capture-parse -f json -- x | python3 -c 'import json, sys; print(json.load(sys.stdin)["grammar"])')"
[[ "$grammar" == 66 ]] || { echo "Expected capture grammar 66, got $grammar" >&2; exit 1; }

mkdir -p "$scratch/vault/2026" "$scratch/out"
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
cat > "$scratch/vault/2026/20261230.md" <<'MD'
## Pomodoros
- [ ] () — Review
  - [[work#^preview]]
MD
cat > "$scratch/vault/work.md" <<'MD'
---
type: "[[area]]"
---

## Tasks
- [ ] #task Review draft ^plain
- [ ] #task Review copy ^preview
	```sase @apollo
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
HEAD = "Fix @work:demo %o:agent "
NOTE = "\n- detail"


def record(config, kind, name, draft):
    if "|" in draft:
        before, after = draft.split("|", 1)
        cursor = len(before.encode())
        text = before + after
    else:
        cursor = len(draft.encode())
        text = draft
    command = {
        "parse": ["capture-parse"],
        "complete": ["capture-complete", "--cursor", str(cursor)],
        "rewrite": ["capture-rewrite", "--cursor", str(cursor)],
        "preview": ["capture", "--dry-run", "--no-clip"],
    }[kind]
    env = dict(
        PATH=os.environ["PATH"],
        HOME=str(root),
        TZ="UTC0",
        BOB_CONFIG_FILE=str(root / f"{config}.yml"),
        BOB_DIR=str(root / "vault"),
        BOB_NOW="2026-12-30 09:00:00",
    )
    result = subprocess.run(
        [bob, *command, "-f", "json", "--", text],
        env=env,
        stdout=subprocess.PIPE,
    )
    if result.returncode:
        sys.exit(f"{config} {kind} {draft!r} failed: {result.stdout.decode()}")
    value = json.loads(result.stdout)
    if kind in ("parse", "complete") and value.get("grammar") != 66:
        sys.exit(f"Expected capture grammar 66, got {value.get('grammar')}")
    (root / "out" / f"{config}-{kind}-{name}.json").write_bytes(
        result.stdout.replace(bytes(root), b"/tmp/bob-sase-recipe-line")
    )
    return value


def expect(condition, message):
    if not condition:
        sys.exit(message)


# Rewrite cases (both edit shapes: `%sa` and whole child `- %sa` bullet).
for config, suffix in (("one", " "), ("two", "")):
    r = record(config, "rewrite", "note", HEAD + "%sa|" + NOTE)
    expect(r.get("rule") == "expand_sase_directive", f"{config} note: {r}")
    expect(r["edits"] == [{"range": {"start": 24, "end": 27}, "replacement": f"\n  %sase:{suffix}"}], f"{config} note: {r}")

    r = record(config, "rewrite", "space", HEAD + "%sa| " + NOTE)
    expect(r.get("rule") == "expand_sase_directive", f"{config} space: {r}")
    expect(r["edits"] == [{"range": {"start": 24, "end": 27}, "replacement": "\n  %sase:"}], f"{config} space: {r}")

    r = record(config, "rewrite", "bullet", "Fix it\n- %sa|" + NOTE)
    expect(r.get("rule") == "expand_sase_directive", f"{config} bullet: {r}")
    expect(r["edits"] == [{"range": {"start": 7, "end": 12}, "replacement": f"  %sase:{suffix}"}], f"{config} bullet: {r}")

r = record("one", "rewrite", "crlf", HEAD + "%sa|\r\n- detail")
expect(r["edits"] == [{"range": {"start": 24, "end": 27}, "replacement": "\r\n  %sase: "}], f"crlf: {r}")
r = record("one", "rewrite", "cr", HEAD + "%sa|\r- detail")
expect(r["edits"] == [{"range": {"start": 24, "end": 27}, "replacement": "\r  %sase: "}], f"cr: {r}")
r = record("one", "rewrite", "unicode", "Fix é🧪 @work:demo %sa|\n- détail")
expect(r.get("rule") == "expand_sase_directive", f"unicode: {r}")
r = record("one", "rewrite", "beneath", "Fix it\n%sa|" + NOTE)
expect(r["edits"] == [{"range": {"start": 7, "end": 10}, "replacement": "  %sase: "}], f"beneath: {r}")

# Parse fixtures for recipe lines, bare CR, and refused child bullet + fix.
record("one", "parse", "empty", HEAD + "\n  %sase: " + NOTE)
record("one", "parse", "plan", HEAD + "\n  %sase: #plan" + NOTE)
record("one", "parse", "clear", HEAD + "\n  %sase!" + NOTE)
record("one", "parse", "cr", "@work Fix\r  %sase: #plan\r- detail")
refused = record("one", "parse", "bullet-refused", "Fix it\n- %sase: #plan\n- detail")
expect(
    any(
        d.get("code") == "invalid_sase_block"
        and d.get("rewrite", {}).get("label") == "Make recipe line"
        for d in refused.get("diagnostics", [])
    ),
    f"expected invalid_sase_block rewrite: {refused}",
)
fixed = record("one", "parse", "bullet-fixed", "Fix it\n  %sase: #plan\n- detail")
expect(not fixed.get("diagnostics"), f"expected clean fixed parse: {fixed}")

# Preload fixtures at grammar 66 (recorded with `two` so `apollo` resolves as a machine).
record("two", "parse", "preload-bare", "@work+preview")
record("two", "parse", "preload-inline", "@work+preview %sase: ")
record("two", "parse", "preload-recipe", "@work+preview\n  %sase: ")
record("two", "parse", "preload-filled", "@work+preview\n  %sase:apollo +demo #plan")
record("two", "preview", "preload-present", "@work+preview")

# Machine chain (`%o:a` -> `\n  %sase:`) and MACHINE menu on the new line.
record("two", "parse", "chain-sigil", "Fix it %o:")
record("two", "complete", "chain-sigil", "Fix it %o:|")
record("two", "parse", "chain-a", "Fix it %o:a")
chain_a = record("two", "complete", "chain-a", "Fix it %o:a|")
expect(
    chain_a.get("auto_apply", {}).get("lead", {}).get("insertion") == "\n  %sase:",
    f"expected recipe-line lead: {chain_a}",
)
record("two", "parse", "chain-agent", "Fix it %o:agent")
record("two", "parse", "chain-colon", "Fix it %o:agent\n  %sase:")
chain_colon = record("two", "complete", "chain-colon", "Fix it %o:agent\n  %sase:|")
expect(chain_colon.get("context") == "sase_machine", f"expected machine menu: {chain_colon}")
record("two", "parse", "chain-p", "Fix it %o:agent\n  %sase:p")
record("two", "complete", "chain-p", "Fix it %o:agent\n  %sase:p|")
record("two", "parse", "chain-apollo", "Fix it %o:agent\n  %sase:apollo ")
record("two", "parse", "chain-default", "Fix it %o:agent\n  %sase: ")
hash_rw = record("two", "rewrite", "glued-hash", "Fix it %o:agent\n  %sase:#|")
expect(hash_rw.get("rule") == "space_sase_recipe", f"expected space_sase_recipe: {hash_rw}")
record("two", "parse", "glued-hash", "Fix it %o:agent\n  %sase:#")
record("two", "parse", "spaced-hash", "Fix it %o:agent\n  %sase: #")
PY

out=Tests/Fixtures/sase-recipe-line
mkdir -p "$out"
cp "$scratch"/out/*.json "$out/"
cat > "$out/README.md" <<EOF
# SASE recipe-line fixtures

Recorded with $version (grammar 66).
\`one-\` files use an empty config. \`two-\` files use two synthetic machines
(\`athena\` default, \`apollo\`). Only the scratch root is normalized.

Set \`BOB_BIN\` to a grammar-66 \`bob\` executable and run
\`Scripts/generate-sase-recipe-line-fixtures.sh\`. The older grammar-53/54
fixtures in \`sase-block/\`, \`sase-shortcut/\`, and \`sase-machine/\` stay
untouched to prove compatibility with older Bob builds.
EOF
