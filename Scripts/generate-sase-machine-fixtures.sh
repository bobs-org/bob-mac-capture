#!/usr/bin/env bash
# Record grammar-54 machine routing without consulting the user's config or vault.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${BOB_BIN:?Set BOB_BIN to a grammar-54 bob executable}"
: "${BOB_CLI_DIR:?Set BOB_CLI_DIR to the matching bob-cli checkout}"
version="$("$BOB_BIN" --version)"
[[ "$version" =~ \.g([0-9a-f]+)$ ]] || { echo "Expected a git build of bob" >&2; exit 1; }
commit="$(git -C "$BOB_CLI_DIR" rev-parse --verify "${BASH_REMATCH[1]}^{commit}")"
scratch="$(mktemp -d /tmp/bob-machine-fixtures.XXXXXX)"
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/vault" "$scratch/out"
cat > "$scratch/config.yml" <<'YML'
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
cat > "$scratch/vault/work.md" <<'MD'
---
type: "[[area]]"
---

## Tasks
- [ ] #task Review draft ^plain
- [ ] #task Review copy ^routed
	```sase @apollo
	+demo #plan
	```
- [ ] #task Review route ^bare
	```sase @apollo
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
           BOB_NOW="2026-12-22 09:00:00")

def record(kind, name, draft):
    cursor = ["--cursor", str(len(draft.encode()))]
    command = {
        "parse": ["capture-parse"],
        "complete": ["capture-complete", *cursor],
        "rewrite": ["capture-rewrite", *cursor],
        "preview": ["capture", "--dry-run", "--no-clip"],
    }[kind]
    result = subprocess.run([bob, *command, "-f", "json", "--", draft], env=env,
                            stdout=subprocess.PIPE)
    if result.returncode:
        sys.exit(f"{kind} {draft!r} failed: {result.stdout.decode()}")
    value = json.loads(result.stdout)
    if kind in ("parse", "complete") and value.get("grammar") != 54:
        sys.exit("Expected capture grammar 54")
    (root/"out"/f"{kind}-{name}.json").write_bytes(
        result.stdout.replace(bytes(root), b"/tmp/bob-machine-fixtures"))
    return value

def expect(condition, message):
    if not condition:
        sys.exit(message)

# Stem, draft, and the replies to record. `p` parse, `c` complete at the end
# of the draft, `d` dry run. Keep in step with sase_machine_fixture_stem in
# Tests/Fixtures/fake-bob.
drafts = [
    ("trigger", "Fix it %sa", "p"),
    ("colon", "Fix it %sase:", "pc"),
    ("colon-s", "Fix it %sase:s", "pc"),
    ("colon-se", "Fix it %sase:se", "pc"),
    ("a", "Fix it %sase:a", "pc"),
    ("p", "Fix it %sase:p", "pc"),
    ("ap", "Fix it %sase:ap", "pc"),
    ("unknown", "Fix it %sase:x", "pc"),
    ("apollo-glued", "Fix it %sase:apollo", "pc"),
    ("apollo", "Fix it %sase:apollo ", "pcd"),
    ("athena", "Fix it %sase:athena ", "pcd"),
    ("apollo-recipe", "Fix it %sase:apollo #plan", "pd"),
    ("default", "Fix it %sase: ", "p"),
    ("default-recipe", "Fix it %sase: #plan", "pd"),
    ("glued-hash", "Fix it %sase:#", "p"),
    ("spaced-hash", "Fix it %sase: #", "p"),
    ("glued-recipe", "Fix it %sase:#plan", "p"),
    ("chain-sigil", "Fix it %o:", "pc"),
    ("chain-a", "Fix it %o:a", "pc"),
    ("chain-agent", "Fix it %o:agent", "pcd"),
    ("chain-colon", "Fix it %o:agent %sase:", "pc"),
    ("chain-p", "Fix it %o:agent %sase:p", "pc"),
    ("chain-apollo", "Fix it %o:agent %sase:apollo ", "pcd"),
    ("chain-athena", "Fix it %o:agent %sase:athena ", "pcd"),
    ("chain-default", "Fix it %o:agent %sase: ", "p"),
    ("plain-sigil", "@work+plain %o:", "pc"),
    ("plain-a", "@work+plain %o:a", "pc"),
    ("plain-agent", "@work+plain %o:agent", "pcd"),
    ("plain-colon", "@work+plain %o:agent %sase:", "pc"),
    ("plain-athena", "@work+plain %o:agent %sase:athena ", "pcd"),
    ("routed-sigil", "@work+routed %o:", "pc"),
    ("routed-a", "@work+routed %o:a", "pc"),
    ("routed-agent", "@work+routed %o:agent", "pcd"),
    ("routed-colon", "@work+routed %o:agent %sase:", "pc"),
    ("routed-bare-colon", "@work+routed %sase:", "pc"),
    ("routed-recipe", "@work+routed %sase: #plan", "pd"),
    ("routed-moved", "@work+routed %sase:athena #plan", "pd"),
    ("routed-clear", "@work+routed %sase!", "pd"),
    ("bare-agent", "@work+bare %o:agent", "pd"),
    ("bare-colon", "@work+bare %sase:", "pc"),
    ("fence", "@work+plain\n```sase @apollo\n#plan\n```", "pd"),
    ("fence-unnamed", "@work+routed\n```sase\n#plan\n+demo\n```", "pd"),
    ("two-items", "@work Fix %sase:apollo #plan\n\n@work Second\n```sase @athena\n+demo\n```", "pd"),
]
replies = {}
for name, draft, kinds in drafts:
    for key, kind in (("p", "parse"), ("c", "complete"), ("d", "preview")):
        if key in kinds:
            replies[kind, name] = record(kind, name, draft)
expect(record("rewrite", "trigger", "Fix it %sa").get("rule") == "expand_sase_directive",
       "expected %sa to expand")
expect(record("rewrite", "glued-hash", "Fix it %sase:#").get("rule") == "space_sase_recipe",
       "expected a recipe sigil to keep the default machine")
menu = replies["complete", "colon"]
expect(menu["context"] == "sase_machine" and len(menu["candidates"]) == 2,
       f"expected the two-machine menu: {menu}")
for name, required in (("chain-a", None), ("plain-a", "absent"), ("routed-a", "absent")):
    lead = replies["complete", name]["auto_apply"]["lead"]
    expect(lead.get("requires", {}).get("existing_sase_block") == required,
           f"unexpected lead requirement for {name}: {lead}")
PY

out=Tests/Fixtures/sase-machine
mkdir -p "$out"
cp "$scratch"/out/*.json "$out/"
cat > "$out/README.md" <<EOF
# SASE machine fixtures

Recorded with $version (bob-cli commit \`$commit\`, grammar 54) and two
configured machines: \`athena\` (the default) and \`apollo\`. Each file is one
complete Bob reply; only the scratch root is normalized.

Set \`BOB_BIN\` to that executable and \`BOB_CLI_DIR\` to a checkout containing
its commit, then run \`Scripts/generate-sase-machine-fixtures.sh\`. The script
creates a scratch vault with a synthetic work note, a fixed clock, and its own
config. In that note \`plain\` has no recipe, \`routed\` stores one on
\`apollo\`, and \`bare\` names \`apollo\` with no recipe.

\`fake-bob\` replays these files for the same drafts when
\`FAKE_BOB_SASE_MACHINES\` is set. \`sase-block/\` stays at grammar 53 as the
older-Bob evidence.
EOF
