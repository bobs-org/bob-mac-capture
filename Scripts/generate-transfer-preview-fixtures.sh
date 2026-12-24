#!/usr/bin/env bash
# Record realistic capture `>` transfer responses and parser spans from Bob.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-transfer-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-transfer-fixture"
fixtures="$repo_root/Tests/Fixtures"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$scratch_root/cache"
cat > "$scratch_root/config.yml" <<'YAML'
relations:
  successor_labels:
    - starts after
YAML

bob() {
  env -i \
    PATH="$PATH" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$scratch_root/cache" \
    BOB_CONFIG_FILE="$scratch_root/config.yml" \
    BOB_DIR="$1" \
    BOB_DAY_FILE="$1/day.md" \
    BOB_NOW="2026-11-03 09:30:00" \
    BOB_REF_JOBS_KICK=off \
    TZ="UTC0" \
    "$bob_bin" "${@:2}"
}

make_vault() {
  local vault="$1"
  mkdir -p "$vault/.obsidian/plugins/obsidian-tasks-plugin"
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

write_basic_vault() {
  local vault="$1"
  make_vault "$vault"
  mkdir -p "$vault"
  cat > "$vault/inbox.md" <<'EOF'
---
type: "[[area]]"
---
## Tasks
- [ ] #task Benchmark logical replication ^bench
  - Try pgbench at 10k TPS
- [ ] #task Cut over prod ^cutover
EOF
  cat > "$vault/db.md" <<'EOF'
---
type: "[[area]]"
---
## Tasks
- [ ] #task Upgrade Postgres to 17 [priority:: 2] ^upgrade
EOF
  cat > "$vault/referrer.md" <<'EOF'
---
type: "[[area]]"
---
See [[inbox#^bench]] for context.
EOF
  cat > "$vault/day.md" <<'EOF'
## Pomodoros

- [ ] Current (0900-0930)
EOF
}

run_dry() {
  local vault="$1"
  local draft="$2"
  local output="$3"
  bob "$vault" capture --dry-run --format json -- "$draft" > "$output"
}

run_failure() {
  local vault="$1"
  local draft="$2"
  local output="$3"
  local expected_code="$4"
  local exit_code
  set +e
  bob "$vault" capture --dry-run --format json -- "$draft" > "$output"
  exit_code=$?
  set -e
  if [[ "$exit_code" -eq 0 ]]; then
    echo "expected $expected_code for: $draft" >&2
    exit 1
  fi
  python3 - "$output" "$expected_code" <<'PY'
import json
import pathlib
import sys

path, expected = sys.argv[1:]
response = json.loads(pathlib.Path(path).read_text())
assert response.get("ok") is False, response
assert response.get("code") == expected, response
PY
}

shot_vault="$scratch_root/screenshot"
make_vault "$shot_vault"
cat > "$shot_vault/work.md" <<'EOF'
---
type: "[[area]]"
---
## Tasks
- [*] #task Add `=<ch>` jumper keymaps (see [[org]])! ^ch-jumper-keymaps
- [*] #task Add `<ctrl+h/l>` capture keymaps to jump to prev/next word! ^capture-ctrl-hl
- [ ] #task Always add capture time to ref marker note! ^always-capture-ref-time
EOF
cat > "$shot_vault/day.md" <<'EOF'
## Pomodoros

- [ ] Current (0900-0930)
EOF
run_dry "$shot_vault" \
  '@work+ch-jumper-keymaps @work+capture-ctrl-hl > @work+always-capture-ref-time' \
  "$scratch_root/screenshot-merge.json"

consequence_vault="$scratch_root/consequences"
make_vault "$consequence_vault"
cat > "$consequence_vault/inbox.md" <<'EOF'
---
type: "[[area]]"
---
## Tasks
- [ ] #task Benchmark logical replication ^bench
- [ ] #task Measure failover window ^measure
  - ⛓️ **DEPENDS ON:** [[db#^prerequisite]]
EOF
cat > "$consequence_vault/db.md" <<'EOF'
---
type: "[[area]]"
---
## Tasks
- [ ] #task Upgrade Postgres to 17 ^upgrade
- [ ] #task Prepare test environment ^prerequisite
EOF
cat > "$consequence_vault/dependents.md" <<'EOF'
---
type: "[[area]]"
---
- [ ] #task Cut over prod ^cutover
  - ⛓️ **DEPENDS ON:** [[inbox#^bench]]
EOF
cat > "$consequence_vault/successors.md" <<'EOF'
---
type: "[[area]]"
---
- [ ] #task Deploy the upgrade ^deploy
  - 🪢 **LINKS:** starts after [[inbox#^bench]]
EOF
cat > "$consequence_vault/day.md" <<'EOF'
## Pomodoros

- [ ] (0900-0930) — BUILD
  - [[inbox#^bench]]
- [ ] (0930-1000) — TEST
  - [[inbox#^measure]]
EOF
run_dry "$consequence_vault" \
  '@inbox+bench @inbox+measure > @db+upgrade' \
  "$scratch_root/consequences-offers.json"

drawer_vault="$scratch_root/drawer"
write_basic_vault "$drawer_vault"
run_dry "$drawer_vault" '@inbox+bench > @db+upgrade#future-work' \
  "$scratch_root/drawer-merge.json"

section_vault="$scratch_root/section"
write_basic_vault "$section_vault"
run_dry "$section_vault" '@inbox+bench > @db#future-work' \
  "$scratch_root/section-merge.json"

tombstone_vault="$scratch_root/tombstone"
write_basic_vault "$tombstone_vault"
python3 - "$tombstone_vault/inbox.md" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
needle = "  - Try pgbench at 10k TPS\n"
assert needle in text
path.write_text(text.replace(
    needle,
    needle + "  - Check replica lag\n  - Capture failover time\n",
    1,
))
PY
run_dry "$tombstone_vault" '@inbox+bench > @db+upgrade' \
  "$scratch_root/tombstone-merge.json"

move_vault="$scratch_root/move"
write_basic_vault "$move_vault"
cat >> "$move_vault/inbox.md" <<'EOF'
- [ ] #task Analyze replica lag ^replica-lag
EOF
run_dry "$move_vault" '@inbox+bench @inbox+replica-lag > @db' \
  "$scratch_root/move.json"

unchanged_vault="$scratch_root/unchanged"
write_basic_vault "$unchanged_vault"
merge_draft='@inbox+bench > @db+upgrade'
bob "$unchanged_vault" capture --format json -- "$merge_draft" \
  > "$scratch_root/unchanged-commit.json"
run_dry "$unchanged_vault" "$merge_draft" "$scratch_root/unchanged-rerun.json"

parse_vault="$scratch_root/parse"
write_basic_vault "$parse_vault"
bob "$parse_vault" capture-parse --format json -- '@inbox+bench > @db' \
  > "$scratch_root/parse-move.json"
bob "$parse_vault" capture-parse --format json -- \
  '@work+ch-jumper-keymaps > @work+always-capture-ref-time' \
  > "$scratch_root/parse-merge.json"
bob "$parse_vault" capture-parse --format json -- '@inbox+bench > @' \
  > "$scratch_root/parse-incomplete.json"
bob "$parse_vault" capture-parse --format json -- '@inbox+bench > @db+' \
  > "$scratch_root/parse-pending-block-id.json"
bob "$parse_vault" capture-parse --format json -- '@inbox+bench > @db#' \
  > "$scratch_root/parse-pending-section.json"
bob "$parse_vault" capture-parse --format json -- '@inbox+bench > @db+upgrade#' \
  > "$scratch_root/parse-pending-drawer.json"

pending_vault="$scratch_root/pending"
write_basic_vault "$pending_vault"
run_failure "$pending_vault" '@inbox+bench > ' \
  "$scratch_root/pending-destination.json" incomplete_transfer
run_failure "$pending_vault" '@inbox+bench > @db+' \
  "$scratch_root/pending-block-id.json" incomplete_transfer_block_id
run_failure "$pending_vault" '@inbox+bench > @db#' \
  "$scratch_root/pending-section.json" incomplete_transfer_section
run_failure "$pending_vault" '@inbox+bench > @db+upgrade#' \
  "$scratch_root/pending-drawer.json" incomplete_transfer_drawer
run_failure "$pending_vault" '@inbox+bnch > ' \
  "$scratch_root/pending-typo-source.json" incomplete_transfer

refusal_vault="$scratch_root/refusal"
write_basic_vault "$refusal_vault"
cat > "$refusal_vault/inbox.md" <<'EOF'
---
type: "[[area]]"
---
## Tasks
- [ ] #task Benchmark logical replication ^bench
  - [ ] #task Add a load test ^bench-sub
EOF
run_failure "$refusal_vault" '@inbox+bench > @db+upgrade' \
  "$scratch_root/refusal-open-subtasks.json" merge_source_open_subtasks
run_failure "$pending_vault" '@inbox+bench > @db extra' \
  "$scratch_root/refusal-extra-text.json" transfer_extra_text

# Notes that hold no tasks: a record in an album, a notebook, and a prose note,
# beside a task, a reading, and an ordinary area section.
write_notes_vault() {
  local vault="$1"
  make_vault "$vault"
  mkdir -p "$vault/question" "$vault/ref"
  cat > "$vault/dev.md" <<'EOF'
---
type: "[[area]]"
---
# Dev

## Tasks

- [ ] #task Try the noodle place ^noodle
  - Ask Sam
  - [ ] book a table
- [ ] #task #ref Read [[ref/athena|How long until athena's root disk fails?]] ^ref-athena
  - Skim it first
EOF
  cat > "$vault/work.md" <<'EOF'
---
type: "[[area]]"
---
# Work

## Tasks

- [ ] #task Dump production ^pgdump

## Ideas

- One
EOF
  cat > "$vault/question.md" <<'EOF'
---
type: [[album]]
emoji: ❓
parent: "[[dev]]"
summary: Questions.
record:
  noun: question
  label: Question
  dated_notes: true
  fields: {}
---

# Questions
EOF
  cat > "$vault/question/disk_life.md" <<'EOF'
---
parent: "[[question]]"
type: "[[record]]"
title: "How much longer will the disk last?"
created: 2026-10-08T12:41:07-0400
---

## Notes

- An old note

## Evidence

- A fact
EOF
  cat > "$vault/lab.md" <<'EOF'
---
type: "[[notebook]]"
parent: "[[dev]]"
summary: Lab.
---

# Lab

- Cloning [created::2026-10-01] ^cloning

## Ideas

- An idea [created::2026-10-01]
EOF
  cat > "$vault/essay.md" <<'EOF'
---
type: "[[prose]]"
summary: Essay.
---

# Essay

## Drafts

- An outline
EOF
  cat > "$vault/ref/athena.md" <<'EOF'
---
type: "[[ref]]"
parent: "[[dev]]"
title: How long until athena's root disk fails?
---
# How long
EOF
  printf 'No type here.\n' > "$vault/loose.md"
  cat > "$vault/day.md" <<'EOF'
## Pomodoros

- [ ] Current (0900-0930)
EOF
}

# Everything here only reads the vault, so one copy serves every draft. The
# names on the left are the fixture names without `.json`.
notes_vault="$scratch_root/notes"
write_notes_vault "$notes_vault"
mkdir -p "$scratch_root/notes-out"
notes_out="$scratch_root/notes-out"
while IFS='|' read -r name draft; do
  run_dry "$notes_vault" "$draft" "$notes_out/$name.json"
done <<'EOF'
capture-transfer-note-record|@dev+noodle > @question/disk_life
capture-transfer-note-notebook|@dev+noodle > @lab
capture-transfer-note-notebook-section|@dev+noodle > @lab#ideas
capture-transfer-note-bullet|@dev+noodle > @lab+cloning
capture-transfer-note-prose|@dev+noodle > @essay#drafts
capture-transfer-note-mixed|@dev+noodle @dev+ref-athena > @lab#ideas
capture-transfer-link-record|@dev+ref-athena > @question/disk_life
capture-transfer-link-area-section|@dev+ref-athena > @work#ideas
EOF
run_dry "$notes_vault" \
  $'@dev+ref-athena > @question/disk_life\n\n@dev+noodle > @lab#ideas' \
  "$notes_out/capture-transfer-note-batch.json"
run_dry "$notes_vault" \
  $'@work+pgdump > @lab\n\n@dev+noodle > @lab#ideas' \
  "$notes_out/capture-transfer-note-batch-one-notebook.json"
# The second item adds lines above the bullet that the first one landed under.
bullets_vault="$scratch_root/bullets"
write_notes_vault "$bullets_vault"
sed -i.orig 's/^- Cloning .*/&\
- Later note [created::2026-10-01] ^later/' "$bullets_vault/lab.md"
rm -- "$bullets_vault/lab.md.orig"
run_dry "$bullets_vault" \
  $'@work+pgdump > @lab+later\n\n@dev+noodle > @lab+cloning' \
  "$notes_out/capture-transfer-note-batch-bullets.json"
while IFS='|' read -r name code draft; do
  run_failure "$notes_vault" "$draft" "$notes_out/$name.json" "$code"
done <<'EOF'
capture-transfer-pending-record|incomplete_transfer_record|@dev+noodle > @question/
capture-transfer-refusal-album|transfer_destination_album|@dev+noodle > @question
capture-transfer-refusal-reference|transfer_destination_record|@dev+noodle > @ref/athena
capture-transfer-refusal-prose|transfer_destination_prose|@dev+noodle > @essay
capture-transfer-refusal-missing-record|record_not_found|@dev+noodle > @question/nope
capture-transfer-refusal-untyped|merge_note_unsupported|@dev+noodle > @loose
EOF
# One draft per state of the address being typed, as the panel asks for it.
while IFS='|' read -r name draft; do
  bob "$notes_vault" capture-parse --format json -- "$draft" \
    > "$notes_out/capture-parse-transfer-$name.json"
  bob "$notes_vault" capture-complete --cursor "$(printf '%s' "$draft" | wc -c)" \
    --format json -- "$draft" > "$notes_out/capture-complete-transfer-$name.json"
done <<'EOF'
note-any|@dev+noodle > @
note-route|@dev+noodle > @q
note-album|@dev+noodle > @question/
note-record-partial|@dev+noodle > @question/dis
note-record|@dev+noodle > @question/disk_life
note-record-sections|@dev+noodle > @question/disk_life#
note-near-section|@dev+noodle > @lab#id
note-new-section|@dev+noodle > @work#new-place
note-bullet|@dev+noodle > @lab+cloning
EOF

linked_vault="$scratch_root/linked"
write_notes_vault "$linked_vault"
link_draft='@dev+ref-athena > @question/disk_life'
bob "$linked_vault" capture --format json -- "$link_draft" \
  > "$notes_out/capture-transfer-link-committed.json"
run_dry "$linked_vault" "$link_draft" "$notes_out/capture-transfer-link-unchanged.json"

# No Bob that lacks `transfer_copy` accepts a record, so the older response is
# this build's own with the additive fields taken out.
python3 - "$notes_out" <<'PY'
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
for name in ("note-record", "link-record"):
    response = json.loads((root / f"capture-transfer-{name}.json").read_text())
    del response["transfer_copy"]
    for merge in response["merges"]:
        del merge["target"]["note_kind"]
    text = json.dumps(response, ensure_ascii=False, indent=2) + "\n"
    (root / f"capture-transfer-{name}-older-bob.json").write_text(text)
PY

python3 - "$scratch_root" <<'PY'
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
def load(name):
    return json.loads((root / name).read_text())

shot = load("screenshot-merge.json")
effects = load("consequences-offers.json")
drawer = load("drawer-merge.json")
section = load("section-merge.json")
tombstone = load("tombstone-merge.json")
move = load("move.json")
unchanged = load("unchanged-rerun.json")
parse_move = load("parse-move.json")
parse_merge = load("parse-merge.json")
parse_incomplete = load("parse-incomplete.json")
parse_pending_block_id = load("parse-pending-block-id.json")
parse_pending_section = load("parse-pending-section.json")
parse_pending_drawer = load("parse-pending-drawer.json")
pending_destination = load("pending-destination.json")
pending_block_id = load("pending-block-id.json")
pending_section = load("pending-section.json")
pending_drawer = load("pending-drawer.json")
pending_typo = load("pending-typo-source.json")
refusal_open_subtasks = load("refusal-open-subtasks.json")
refusal_extra_text = load("refusal-extra-text.json")

assert shot.get("kind") == "task_merge" and len(shot.get("merges", [])) == 2, shot
assert "[[org]]" in shot["merges"][0]["source"]["title"], shot
assert "`=<ch>`" in shot["merges"][0]["source"]["title"], shot
shot_roles = [role for block in shot.get("task_blocks", []) for role in block.get("roles", [])]
assert "merge_target" in shot_roles and shot_roles.count("merge_source") == 2, shot

records = effects.get("merges", [])
assert effects.get("kind") == "task_merge" and len(records) == 2, effects
assert all(record.get("previous_status_name") == "Ready" for record in records), records
assert all(record.get("status_name") == "Cancelled" for record in records), records
assert all(record.get("target", {}).get("line") for record in records), records
assert all("created" in record.get("target", {}) for record in records), records
assert any(record.get("consequences") for record in records), records
assert any(
    row.get("kind") == "dependent" and "Cut over prod" in row.get("text", "")
    for record in records for row in record.get("consequences", [])
), records
assert any(
    row.get("kind") == "prerequisite_left" for record in records
    for row in record.get("consequences", [])
), records
assert any(
    row.get("kind") == "successor_orphaned" for record in records
    for row in record.get("consequences", [])
), records
assert len(effects.get("merge_offers", [])) >= 1, effects
assert all(row.get("trigger") == "merge" for row in effects["merge_offers"]), effects

assert drawer.get("kind") == "task_merge" and drawer["merges"][0]["target"]["created"] is True, drawer
assert any(
    "merge_target" in block.get("roles", []) for block in drawer.get("task_blocks", [])
), drawer
assert section.get("kind") == "task_merge" and section["merges"][0]["target"]["created"] is True, section
assert section["merges"][0]["target"].get("section") == "Future Work", section
section_blocks = section.get("section_blocks", [])
assert len(section_blocks) == 1 and section_blocks[0].get("heading") == "Future Work", section
assert section_blocks[0].get("created") is True, section_blocks
assert section_blocks[0].get("roles") == ["merge_target"], section_blocks
assert section_blocks[0].get("lines", [])[0].get("text") == "## Future Work", section_blocks
assert tombstone.get("kind") == "task_merge", tombstone
# The cancelled source keeps the notes that were copied out of it.
assert tombstone["merges"][0]["moved_notes"] == 3, tombstone
assert any(
    "merge_source" in block.get("roles", [])
    and sum(line.get("change") == "unchanged" for line in block.get("lines", [])) == 3
    for block in tombstone.get("task_blocks", [])
), tombstone

assert move.get("kind") == "task_move" and len(move.get("moves", [])) == 2, move
assert all(row.get("destination_line") and row.get("destination_section") == "Tasks" for row in move["moves"]), move
assert all(row.get("status_name") == "Ready" for row in move["moves"]), move
move_blocks = [block for block in move.get("task_blocks", []) if "moved" in block.get("roles", [])]
assert len(move_blocks) == 2, move
assert all(block.get("moved_from", {}).get("relative_target") == "inbox.md" for block in move_blocks), move
assert move_blocks[0]["moved_from"]["line"] == 5, move_blocks
assert all(block["moved_from"]["line"] > 0 for block in move_blocks), move_blocks
assert unchanged.get("kind") == "task_merge", unchanged
assert all(row.get("outcome") == "unchanged" for row in unchanged.get("merges", [])), unchanged
assert not any(
    role in {"merge_target", "merge_source", "moved"}
    for block in unchanged.get("task_blocks", []) for role in block.get("roles", [])
), unchanged
assert not unchanged.get("section_blocks"), unchanged

assert parse_move.get("mode") == "task_move", parse_move
assert parse_merge.get("mode") == "task_merge", parse_merge
assert "transfer_destination" in parse_incomplete.get("needs", []), parse_incomplete
assert "block_id" in parse_pending_block_id.get("needs", []), parse_pending_block_id
assert "section" in parse_pending_section.get("needs", []), parse_pending_section
assert "drawer" in parse_pending_drawer.get("needs", []), parse_pending_drawer
for response, need in [
    (pending_destination, "transfer_destination"),
    (pending_block_id, "block_id"),
    (pending_section, "section"),
    (pending_drawer, "drawer"),
]:
    pending = response.get("transfer_pending")
    assert pending and pending.get("need") == need, response
    assert len(pending.get("sources", [])) == 1, response
    assert len(pending.get("forms", [])) == 6, response
assert not any(row.get("active") for row in pending_destination["transfer_pending"]["forms"]), pending_destination
assert next(row for row in pending_block_id["transfer_pending"]["forms"] if row["form"] == "@note+task")["active"], pending_block_id
assert next(row for row in pending_section["transfer_pending"]["forms"] if row["form"] == "@note#section")["active"], pending_section
assert next(row for row in pending_drawer["transfer_pending"]["forms"] if row["form"] == "@note+task#drawer")["active"], pending_drawer
assert pending_typo["transfer_pending"]["sources"][0]["error"]["code"] == "missing_task", pending_typo
assert refusal_open_subtasks.get("code") == "merge_source_open_subtasks", refusal_open_subtasks
assert refusal_extra_text.get("code") == "transfer_extra_text", refusal_extra_text

def note(name):
    return load(f"notes-out/capture-{name}.json")

for name, action, place, kind, note_kind in [
    ("note-record", "Merge", "❓ How much longer will the disk last? › Notes", "section", "record"),
    ("note-notebook", "Merge", "📓 Lab", "notebook", "notebook"),
    ("note-notebook-section", "Merge", "📓 Lab › Ideas", "section", "notebook"),
    ("note-bullet", "Merge", "📓 Lab › ^cloning", "note_bullet", "notebook"),
    ("note-prose", "Merge", "Essay › Drafts", "section", "prose"),
    ("note-mixed", "Merge", "📓 Lab › Ideas", "section", "notebook"),
    ("link-record", "Link", "❓ How much longer will the disk last? › Notes", "section", "record"),
    ("link-area-section", "Link", "work › Ideas", "section", None),
]:
    response = note(f"transfer-{name}")
    copy = response["transfer_copy"]
    assert copy["action"] == action and copy["preview"].endswith(place), (name, copy)
    target = response["merges"][0]["target"]
    assert (target["kind"], target.get("note_kind")) == (kind, note_kind), (name, target)
    assert len(response["section_blocks"]) == 1, (name, response)
link = note("transfer-link-record")
assert [row["outcome"] for row in link["merges"]] == ["linked"], link
assert link["merges"][0]["status_name"] == "Ready" and not link.get("task_blocks"), link
assert [row["outcome"] for row in note("transfer-note-mixed")["merges"]] == ["merged", "linked"]
batch = note("transfer-note-batch")
assert len(batch["captures"]) == 2 and len(batch["section_blocks"]) == 2, batch
one_notebook = note("transfer-note-batch-one-notebook")
assert [row["heading"] for row in one_notebook["section_blocks"]] == ["📓 Lab", "Ideas"]
bullets = note("transfer-note-batch-bullets")
moved = bullets["captures"][0]["merges"][0]["target"]["line"]
assert bullets["section_blocks"][0]["line"] > moved, "the first bullet no longer moves"
assert note("transfer-link-committed")["transfer_copy"]["committed"].startswith("Linked 1 reading in")
unchanged_link = note("transfer-link-unchanged")
assert [row["outcome"] for row in unchanged_link["merges"]] == ["unchanged"], unchanged_link
assert unchanged_link["transfer_copy"]["unchanged"].startswith("Already linked in"), unchanged_link
forms = note("transfer-pending-record")["transfer_pending"]["forms"]
assert [row["form"] for row in forms if row["active"]] == ["@album/record"], forms

assert note("parse-transfer-note-album")["needs"] == ["record"]
for name, kind, block_id in [
    ("note-route", "note", None),
    ("note-record-partial", "section", None),
    ("note-near-section", "section", None),
    ("note-bullet", "note_bullet", "cloning"),
]:
    destination = note(f"parse-transfer-{name}")["transfer"]["destination"]
    assert (destination["kind"], destination.get("block_id")) == (kind, block_id), destination
album = next(
    row for row in note("complete-transfer-note-any")["candidates"] if row["kind"] == "record")
assert album["replacement"] == "question/" and album["consequence"] == "pick a record ›", album
assert album["continuation"]["next_missing_field"] is False, album
record = note("complete-transfer-note-album")
assert record["context"] == "record_target", record
assert record["candidates"][0]["replacement"] == "@question/disk_life", record
assert "continuation" not in record["candidates"][0], record
assert note("complete-transfer-note-near-section")["warnings"], "near miss lost its hint"
assert note("complete-transfer-note-new-section")["candidates"][0]["creates"] is True
for parsed in (parse_move, parse_merge):
    kinds = {span["kind"] for span in parsed.get("spans", [])}
    assert {"transfer_source", "transfer_arrow", "transfer_destination"} <= kinds, parsed
PY

persist "$scratch_root/screenshot-merge.json" capture-transfer-merge.json
persist "$scratch_root/consequences-offers.json" capture-transfer-consequences-offers.json
persist "$scratch_root/drawer-merge.json" capture-transfer-drawer-merge.json
persist "$scratch_root/section-merge.json" capture-transfer-section-merge.json
persist "$scratch_root/tombstone-merge.json" capture-transfer-tombstone-merge.json
persist "$scratch_root/move.json" capture-transfer-move.json
persist "$scratch_root/unchanged-rerun.json" capture-transfer-unchanged-merge.json
persist "$scratch_root/parse-move.json" capture-parse-transfer-move.json
persist "$scratch_root/parse-merge.json" capture-parse-transfer-merge.json
persist "$scratch_root/parse-incomplete.json" capture-parse-transfer-incomplete.json
persist "$scratch_root/parse-pending-block-id.json" capture-parse-transfer-pending-block-id.json
persist "$scratch_root/parse-pending-section.json" capture-parse-transfer-pending-section.json
persist "$scratch_root/parse-pending-drawer.json" capture-parse-transfer-pending-drawer.json
persist "$scratch_root/pending-destination.json" capture-transfer-pending-destination.json
persist "$scratch_root/pending-block-id.json" capture-transfer-pending-block-id.json
persist "$scratch_root/pending-section.json" capture-transfer-pending-section.json
persist "$scratch_root/pending-drawer.json" capture-transfer-pending-drawer.json
persist "$scratch_root/pending-typo-source.json" capture-transfer-pending-typo-source.json
persist "$scratch_root/refusal-open-subtasks.json" capture-transfer-refusal-open-subtasks.json
persist "$scratch_root/refusal-extra-text.json" capture-transfer-refusal-extra-text.json
# The panel never completes these two states, so only their parses are kept.
rm -- "$notes_out/capture-complete-transfer-note-route.json" \
  "$notes_out/capture-complete-transfer-note-bullet.json"
for output in "$notes_out"/*.json; do
  persist "$output" "$(basename "$output")"
done
echo "wrote capture transfer fixtures to $fixtures"
