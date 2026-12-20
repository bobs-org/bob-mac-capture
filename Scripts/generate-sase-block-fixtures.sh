#!/usr/bin/env bash
# Record the grammar-52 contract without consulting the user's config or vault.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${BOB_BIN:?Set BOB_BIN to a grammar-52 bob executable}"
: "${BOB_CLI_DIR:?Set BOB_CLI_DIR to the matching bob-cli checkout}"
version="$("$BOB_BIN" --version)"
[[ "$version" =~ \.g([0-9a-f]+)$ ]] || { echo "Expected a git build of bob" >&2; exit 1; }
commit="$(git -C "$BOB_CLI_DIR" rev-parse --verify "${BASH_REMATCH[1]}^{commit}")"
scratch="$(mktemp -d /tmp/bob-sase-fixtures.XXXXXX)"
trap 'rm -rf -- "$scratch"' EXIT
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
    if not preview and value.get("grammar") != 52:
        sys.exit("Expected capture grammar 52")
    kind = "preview" if preview else "parse"
    (root/f"{kind}-{name}.json").write_bytes(
        raw.replace(bytes(root), b"/tmp/bob-sase-fixtures")
    )

vectors = json.loads((root/"parse.json").read_bytes())
for name, vector in zip(["tail", "crlf", "unclosed"], vectors, strict=True):
    record(name, vector["input"])
record("two-items", "@work Fix %sase: #plan\n\n@work Second\n```sase\n+demo\n```")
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
PY

out=Tests/Fixtures/sase-block
mkdir -p "$out"
cp "$scratch"/*.json "$out/"
cat > "$out/README.md" <<EOF
# SASE block fixtures

Recorded with $version (bob-cli commit \`$commit\`, grammar 52).
\`parse.json\` is the byte-for-byte upstream \`tests/fixtures/capture_sase/parse.json\`
at that commit. The other parses include the full Bob response. Preview files
are dry runs for the matching parse inputs. Only the scratch root is normalized.

Set \`BOB_BIN\` to that executable and \`BOB_CLI_DIR\` to a checkout containing
its commit, then run \`Scripts/generate-sase-block-fixtures.sh\`. The script
creates a scratch vault with a synthetic work note, a fixed clock and empty
config. The invalid target has two direct recipe fences.
EOF
