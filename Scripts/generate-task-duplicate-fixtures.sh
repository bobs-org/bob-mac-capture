#!/usr/bin/env bash
# Record what the Duplicate card asks of the bob-cli implementation.
# Inputs are written only to an isolated synthetic vault; never use PATH bob.
#
# Outputs:
#   task-duplicate-tasks.json     the card's open rows
#   task-duplicate-closed.json    the same card after Command-X
#   task-duplicate-replies.tsv    one `capture-draft` call per line
#
# The columns of the last file are a name, the note, the task ref, the caret
# line, the draft as a JSON string, the exit status, and the reply. fake-bob
# replays a line when the four request columns match. Swift tests decode every
# line, including the drafts whose accents macOS would respell in an argument.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (for example bob-cli/target/debug/bob)." >&2
  exit 1
fi

scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/bob-task-duplicate-fixtures.XXXXXX")"
trap 'rm -rf -- "$scratch_root"' EXIT
vault="$scratch_root/vault"
mkdir -p "$vault/2026" "$vault/.obsidian/plugins/obsidian-tasks-plugin" \
  "$scratch_root/cache"

cat > "$scratch_root/config.yml" <<'YAML'
plan:
  max_ready_per_note: 5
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
      {"symbol":"*","name":"Next","type":"ON_HOLD"},
      {"symbol":"/","name":"In Progress","type":"IN_PROGRESS"}
    ]
  }
}
JSON

cat > "$vault/2026/20261114.md" <<'MD'
---
type: "[[day]]"
---
# Saturday

## Pomodoros
MD

cat > "$vault/work.md" <<'MD'
---
type: "[[area]]"
---
# Work

## Tasks
- [ ] #task Fix the parser ^parser
    - [ ] Handle CRLF
    - **Test ideas**
        - Try an empty file
    - [ ] #task Parser drops CRLF
- [ ] #task Water the plants
- [ ] #task Renew the passport
- [x] #task Paint the fence [completion::2026-11-02]
MD

export BOB_DIR="$vault"
export BOB_CONFIG_FILE="$scratch_root/config.yml"
export BOB_DAY_FILE="$vault/2026/20261114.md"
export BOB_NOW="2026-11-14 09:00:00"
export XDG_CACHE_HOME="$scratch_root/cache"

python3 -B - "$bob_bin" "$vault" "$repo_root/Tests/Fixtures" <<'PY'
import json
import pathlib
import subprocess
import sys

bob, vault, fixtures = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])


def run(*arguments):
    # Bytes, so that CRLF and a lone CR survive.
    done = subprocess.run([bob, *arguments], capture_output=True)
    return done.returncode, done.stdout.decode(), done.stderr.decode()


def pool(name, *options):
    status, stdout, stderr = run(
        "capture-complete", "--all-tasks", "--goto", "tasks", *options,
        "--cursor", "0", "--format", "json", "--", "",
    )
    assert status == 0, stderr
    # /private first: macOS resolves /tmp and $TMPDIR through it.
    for prefix in ("/private" + str(vault), str(vault)):
        stdout = stdout.replace(prefix, "/tmp/bob-task-duplicate-fixture-vault")
    (fixtures / name).write_text(stdout)
    return {row["text"]: row for row in json.loads(stdout)["candidates"]}


tasks = pool("task-duplicate-tasks.json")
tasks |= pool("task-duplicate-closed.json", "--closed-tasks")
replies = []


def copy(name, task, line, draft, code=None):
    row = tasks[task]
    status, stdout, stderr = run(
        "capture-draft", "--format", "json", "--note", row["note_path"],
        "--task-ref", row["ref"], "--at", str(line), "--", draft,
    )
    reply = json.loads(stdout)
    assert status == (1 if code else 0) and reply.get("code") == code, (name, stdout, stderr)
    columns = [name, row["note_path"], row["ref"], str(line),
               json.dumps(draft, ensure_ascii=False), str(status), stdout.strip()]
    assert not any("\t" in column or "\n" in column for column in columns), name
    replies.append("\t".join(columns))
    return reply


plants, parser = "Water the plants", "Fix the parser"
first = copy("empty", plants, 1, "")["insert"]["text"]
copy("again", plants, 1, first)
copy("then-parser", parser, 1, first)
copy("notes", parser, 1, "")
copy("closed", "Paint the fence", 1, "")
copy("one-line", plants, 1, "Buy milk")
copy("same-as-filter", plants, 1, "water")
copy("selection", plants, 2, "Buy milk\n- Two liters\n\nCall Ana 🧭")
copy("emoji", plants, 2, "Ship 🧪\n")
copy("lf", plants, 1, "Café 🧪\n\nGo 🧭")
copy("crlf", plants, 1, "Café 🧪\r\n\r\nGo 🧭")
copy("cr", plants, 1, "Café 🧪\r\rGo 🧭")
copy("lf-gap", plants, 3, "Café 🧪\n\n\n\nGo 🧭")
copy("crlf-end", plants, 3, "Café 🧪\r\n\r\n")
copy("cr-end", plants, 2, "Café 🧪\r")
copy("spaces", plants, 1, "   ")
copy("refused", plants, 1, "@@", "draft_would_change")

# The rows are on screen while the note changes. A task that only moved is
# still found, and the reply names its new line.
note = vault / "work.md"
note.write_text(note.read_text().replace("## Tasks\n", "## Tasks\n\n"))
copy("moved", plants, 1, "Plan the week")
note.write_text(note.read_text().replace("Renew the passport", "Renew both passports"))
copy("changed", "Renew the passport", 1, "", "task_changed")
(fixtures / "task-duplicate-replies.tsv").write_bytes(("\n".join(replies) + "\n").encode())
PY
