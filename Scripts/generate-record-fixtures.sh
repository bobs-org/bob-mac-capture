#!/usr/bin/env bash
# Generate truthful Record Card fixtures from a landed Bob binary.
# Follows Scripts/generate-task-type-fixtures.sh conventions:
# isolated vault, explicit BOB_BIN (never PATH bob), documented inputs.
#
# Inputs (scratch vault only):
#   records:
#     restaurant (dir eat, label Restaurant, emoji 🍽️, dated_notes true)
#       status: required described flat choices {to_try, liked}
#       section: described outline choices through depth two
#       visibility: deliberately undescribed field; one described and one undescribed choice
#       category: required suggest
#       location: required suggest
#       occasion: non-suggest text; rating: bounded number
#       companions: link list default [["[[kelly]]"]]
#       visited: date
#       url: url
#     podcast (dir podcasts, label Podcast)
#       status: required choices {to_try, subscribed}
#       category: required suggest
#     movie (dir movies, label Movie, emoji 🎬)
#     item (dir single, label Item; one current record and no sibling records)
#       status: required choices {to_watch, watched}
#       genre: required suggest
#   vault:
#     eat/nagi.md (Ramen, Clark, ## Evidence heading), eat/ramen_ya.md
#       (Ramen, Westfield), eat/cafe_moo.md (Unicode title "Café Møø"),
#       eat/ninja_sushi.md (Sushi, Westfield), plus five more restaurants
#       with unique categories so value lists exceed six rows
#     podcasts/techmeme.md, mac_inbox.md, dev.md (area for mixed items,
#       with one ID-bearing and one ID-less task for Task Wikilink picks)
#     single/only.md (the sole record in its album; bare `+` is empty),
#     movies album only (no committed movie notes; cached tests inject the
#       movies/ target and the follow-up uses the title-bearing
#       "The Little Mermaid @movies/ " draft)
#     day note 2026/20261030.md, BOB_NOW=2026-10-30 09:00:00
#
# Fixtures cover incomplete, complete, invalid, default, optional-empty,
# explicit stem, Unicode, mixed items, record_field/record_value
# (caret, next-missing first/middle/last, named field), route record rows,
# section record_create rows, capture-targets record rows, movie
# title-bearing incomplete/next-missing (mermaid, buy-milk, empty),
# Blaze bare/incomplete for the rewrite flow, a title-less `@eat/`
# parse/complete/rewrite (literal slash, record_target list), and an
# create/update note links, refreshed/accepted note lists, Task Wikilink
# pickers (including ID-less rows), and an older-Bob fixture checked in
# by hand (not generated). Commit
# operations affect only the scratch vault.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bob_bin="${BOB_BIN:-}"
if [[ -z "$bob_bin" || ! -x "$bob_bin" ]]; then
  echo "Set BOB_BIN to a built bob binary (e.g. bob-cli's CARGO_TARGET_DIR/debug/bob)." >&2
  exit 1
fi
bob_commit="${BOB_COMMIT:-}"
if [[ -z "$bob_commit" ]]; then
  bob_commit="$("$bob_bin" --version 2>/dev/null || echo unknown)"
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-record-fixture.XXXXXX)"
trap 'rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-record-fixture"
fixtures="$repo_root/Tests/Fixtures"
vault="$scratch_root/vault"
vault2="$scratch_root/rules-vault"
config="$scratch_root/config.yml"
cache="$scratch_root/cache"
NOW="2026-10-30 09:00:00"
mkdir -p "$scratch_root/config" "$scratch_root/state" "$cache"
mkdir -p "$vault/.obsidian/plugins/obsidian-tasks-plugin" "$vault/2026" "$vault/eat" "$vault/podcasts" "$vault/movies" "$vault/single"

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

# Record schemas live in album notes (bob-cli album-model phase); the config
# carries no `records:` block so every kind resolves from its album.
cat > "$config" <<'YAML'
# Scratch config for record fixtures: no `records:` block (album-owned schemas).
YAML

cat > "$vault/body.md" <<'MD'
---
type: "[[area]]"
---
# Body

## Tasks
MD
cat > "$vault/eat.md" <<'MD'
---
parent: "[[body]]"
type: "[[album]]"
summary: Restaurants we have tried or want to try.
emoji: "🍽️"
record:
  noun: restaurant
  label: Restaurant
  dated_notes: true
  fields:
    status:
      required: true
      description: Choose whether this place is a plan or one we enjoyed.
      values:
        to_try:
          label: "To try"
          description: A place we have not visited but want to try.
        liked:
          label: "Liked"
          description: A place we visited and would recommend returning to.
    section:
      description: Pick the section whose argument the zettel makes.
      values:
        what:
          label: "🧱 What is SASE?"
          description: "The main argument about SASE and its structure."
        memory:
          label: "🧠 Memory"
          parent: what
          description: "How agents preserve useful project context."
        glossary:
          label: "📚 Glossary"
          parent: memory
          description: "Terms and definitions maintained as a memory web."
    visibility:
      values:
        public:
          label: Public
          description: Available to everyone with the link.
        private:
          label: Private
    category:
      required: true
      suggest: true
      description: What kind of place it is, reusing an earlier spelling so suggestions group it.
    location:
      required: true
      suggest: true
      description: The town it's in, reusing an earlier spelling so places group together.
    occasion:
      description: The reason we came, in the spelling we use for repeat visits.
    rating:
      values: number
      min: 1
      max: 5
      description: Our rating from one to five, using the same scale each time.
    companions:
      values: link
      list: true
      default: ["[[kelly]]"]
      description: Who we went with, as note links on top of the Kelly default.
    visited:
      values: date
      description: The most recent day we ate here; move it forward after each visit.
    url:
      values: url
      description: The restaurant's own site or menu page, else a maps or search link.
---
# Restaurants

Add one with `Name @eat/`.
MD
cat > "$vault/podcasts.md" <<'MD'
---
parent: "[[dev]]"
type: "[[album]]"
summary: Podcasts we follow.
emoji: "🎙️"
record:
  noun: podcast
  label: Podcast
  fields:
    status:
      required: true
      values:
        to_try: "To try"
        subscribed: "Subscribed"
    category:
      required: true
      suggest: true
---
# Podcasts

Add one with `Name @podcasts/`.
MD
cat > "$vault/movies.md" <<'MD'
---
parent: "[[body]]"
type: "[[album]]"
summary: Movies we have watched or want to watch.
emoji: "🎬"
record:
  noun: movie
  label: Movie
  fields:
    status:
      required: true
      values:
        to_watch: "To watch"
        watched: "Watched"
    genre:
      required: true
      suggest: true
---
# Movies

Add one with `Name @movies/`.
MD
cat > "$vault/mac_inbox.md" <<'MD'
---
type: "[[area]]"
---
# Mac inbox

## Tasks
MD
cat > "$vault/dev.md" <<'MD'
---
type: "[[area]]"
---
# Dev

## Tasks

- [ ] Plan dinner #task ^dinner
- [ ] Book a table #task
MD
cat > "$vault/eat/nagi.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Nagi"
status: liked
category: "Ramen"
location: "Clark"
---
# Nagi

## Evidence

## Notes
MD
cat > "$vault/single.md" <<'MD'
---
parent: "[[body]]"
type: "[[album]]"
summary: The isolated one-record album used to prove a settled empty sibling list.
record:
  noun: item
  label: Item
  fields:
    status:
      required: true
      values:
        open: Open
---
# Single

One current record with no siblings.
MD
cat > "$vault/single/only.md" <<'MD'
---
parent: "[[single]]"
type: "[[item]]"
title: "Only Record"
status: open
---
# Only Record

## Notes
MD
cat > "$vault/eat/ramen_ya.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Ramen Ya"
status: liked
category: "Ramen"
location: "Westfield"
---
# Ramen Ya

## Notes
MD
cat > "$vault/eat/cafe_moo.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Café Møø"
status: liked
category: "Cafe"
location: "Clark"
---
# Café Møø

## Notes
MD
cat > "$vault/eat/pizza_roma.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Pizza Roma"
status: liked
category: "Pizza"
location: "Clark"
---
# Pizza Roma

## Notes
MD
cat > "$vault/eat/taco_luna.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Taco Luna"
status: liked
category: "Tacos"
location: "Westfield"
---
# Taco Luna

## Notes
MD
cat > "$vault/eat/thai_orchid.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Thai Orchid"
status: liked
category: "Thai"
location: "Clark"
---
# Thai Orchid

## Notes
MD
cat > "$vault/eat/burger_joint.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Burger Joint"
status: liked
category: "Burgers"
location: "Clark"
---
# Burger Joint

## Notes
MD
cat > "$vault/eat/sushi_den.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Sushi Den"
status: liked
category: "Sushi"
location: "Westfield"
---
# Sushi Den

## Notes
MD
cat > "$vault/eat/ninja_sushi.md" <<'MD'
---
parent: "[[eat]]"
type: "[[restaurant]]"
title: "Ninja Sushi"
status: liked
category: "Sushi"
location: "Westfield"
---
# Ninja Sushi

## Notes
MD
cat > "$vault/podcasts/techmeme.md" <<'MD'
---
parent: "[[podcasts]]"
type: "[[podcast]]"
title: "Techmeme"
status: subscribed
category: "Tech"
---
# Techmeme
MD
cat > "$vault/2026/20261030.md" <<'MD'
## Pomodoros

- [ ] Current (0900-0930)
MD

# Rules vault (separate scratch vault): a root album with choice rules and a
# required `values: area` field, plus the areas its candidates resolve
# against. Kept apart from the main vault so exercising rules and area
# completion cannot shift any existing committed fixture.
mkdir -p "$vault2/2026"
cat > "$vault2/root.md" <<'MD'
---
type: "[[area]]"
---
# Root
MD
cat > "$vault2/dev.md" <<'MD'
---
type: "[[area]]"
parent: "[[root]]"
summary: Work projects and notes.
---
# Dev
MD
cat > "$vault2/love.md" <<'MD'
---
type: "[[area]]"
parent: "[[dev]]"
summary: People and fun.
---
# Love
MD
cat > "$vault2/trail.md" <<'MD'
---
parent: "[[root]]"
type: "[[album]]"
summary: Root-album trail entries with choice rules and an area field.
emoji: "🥾"
record:
  noun: entry
  label: Entry
  fields:
    status:
      required: true
      description: Whether this trail entry is a plan or a completed hike.
      always_sets: [category]
      values:
        to_try:
          label: "To try"
          description: A trail we have not hiked but want to try.
          rules:
            set: {category: Planned}
        liked:
          label: "Liked"
          description: A trail we hiked and would recommend.
          rules:
            set: {category: Day hike}
            require: [location]
    area:
      required: true
      description: The area this trail sits in.
      values: area
    category:
      required: true
      suggest: true
      description: What kind of outing this entry records.
    location:
      suggest: true
      description: The town or trailhead.
---
# Trails

Add one with `Name @trail/`.
MD
cat > "$vault2/2026/20261030.md" <<'MD'
## Pomodoros

- [ ] Current (0900-0930)
MD

bob() {
  env -i \
    PATH="$PATH" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$cache" \
    BOB_CONFIG_FILE="$config" \
    BOB_DIR="$vault" \
    BOB_DAY_FILE="$vault/2026/20261030.md" \
    BOB_NOW="$NOW" \
    BOB_REF_JOBS_KICK=off \
    TZ="UTC0" \
    "$bob_bin" "$@"
}

assert_json() {
  local out="$1"
  if ! python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$fixtures/$out"
  then
    echo "fixture $out is not JSON:" >&2
    cat "$fixtures/$out" >&2
    exit 1
  fi
}

persist() {
  python3 - "$1" "$fixtures/$2" "$scratch_root" "$stable_root" <<'PY'
import json
import pathlib
import sys

source, destination, scratch_root, stable_root = sys.argv[1:]
text = pathlib.Path(source).read_text()
for prefix in ("/private" + scratch_root, scratch_root):
    text = text.replace(prefix, stable_root)
json.loads(text)
pathlib.Path(destination).write_text(text)
PY
}

bob2() {
  env -i \
    PATH="$PATH" \
    XDG_CONFIG_HOME="$scratch_root/config" \
    XDG_STATE_HOME="$scratch_root/state" \
    XDG_CACHE_HOME="$cache" \
    BOB_CONFIG_FILE="$config" \
    BOB_DIR="$vault2" \
    BOB_DAY_FILE="$vault2/2026/20261030.md" \
    BOB_NOW="$NOW" \
    BOB_REF_JOBS_KICK=off \
    TZ="UTC0" \
    "$bob_bin" "$@"
}

run_parse() {
  local draft="$1"
  local out="$2"
  bob capture-parse --format json -- "$draft" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_parse_rules() {
  local draft="$1"
  local out="$2"
  bob2 capture-parse --format json -- "$draft" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_complete_rules() {
  local draft="$1"
  local cursor="$2"
  local out="$3"
  shift 3
  bob2 capture-complete -b "$vault2" --cursor "$cursor" --format json "$@" -- "$draft" \
    > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_complete() {
  local draft="$1"
  local cursor="$2"
  local out="$3"
  shift 3
  bob capture-complete -b "$vault" --cursor "$cursor" --format json "$@" -- "$draft" \
    > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_rewrite() {
  local draft="$1"
  local cursor="$2"
  local out="$3"
  bob capture-rewrite --cursor "$cursor" --format json -- "$draft" \
    > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_targets() {
  local out="$1"
  bob capture-targets --format json > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_capture_dry() {
  local draft="$1"
  local out="$2"
  bob capture -b "$vault" --format json --dry-run -- "$draft" \
    > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_capture_commit() {
  local draft="$1"
  local out="$2"
  bob capture -b "$vault" --format json -- "$draft" > "$scratch_root/raw.json"
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

run_capture_refusal() {
  local draft="$1"
  local out="$2"
  local expected="$3"
  local status=0
  bob capture -b "$vault" --format json --dry-run -- "$draft" \
    > "$scratch_root/raw.json" || status=$?
  if [[ "$status" != "$expected" ]]; then
    echo "capture refusal for $out exited $status (expected $expected):" >&2
    cat "$scratch_root/raw.json" >&2
    exit 1
  fi
  persist "$scratch_root/raw.json" "$out"
  assert_json "$out"
}

cursor_of() {
  printf '%s' "$1" | wc -c
}

# Parse fixtures.
run_parse "Ramen Nagi @eat/" record-parse-incomplete.json
run_parse "Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark" record-parse-complete.json
run_parse "Ramen Nagi @eat/
- status:: nope
- category:: Ramen
- location:: Clark" record-parse-invalid.json
run_parse "Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark
- companions::" record-parse-optional-empty.json
OPTIONAL_CARET="Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark
- visited:: "
run_parse "$OPTIONAL_CARET" record-parse-optional-caret.json
run_parse "Ramen Nagi @eat/^custom-stem" record-parse-explicit-stem.json
run_parse "Café Møø @eat/" record-parse-unicode.json
run_parse "Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark

Fix parser @dev" record-parse-mixed.json
run_parse "Ramen Nagi @eat/^custom-stem
- status:: liked" record-parse-explicit-stem-partial.json
run_parse "Ramen Nagi @eat/
- status:: to_try" record-parse-status-only.json
run_parse "Ramen Nagi @eat/
- status:: liked" record-parse-status-liked.json
run_parse "Ramen Nagi @eat/
- status:: liked
- category:: Ramen" record-parse-status-category.json
run_parse "Ramen Nagi @eat/

Talk Python @podcasts/" record-parse-two-records.json
run_parse "Ramen Nagi @eat/
- " record-parse-field.json
run_parse "Ramen Nagi @eat/
- status:: " record-parse-status-caret.json
run_parse "Ramen Nagi @eat/
- section:: " record-parse-choice-caret.json
run_parse "Ramen Nagi @eat/
- status:: liked
- category:: " record-parse-category-caret.json
run_parse "@eat/nagi" record-parse-existing.json
run_parse "Went back @eat/nagi
- status:: liked" record-parse-title-first-update.json
run_parse "Blaze @eat" record-parse-bare-album.json
run_parse "@eat/" record-parse-eat-bare.json
run_parse "The Little Mermaid @movies/ " record-parse-movie-incomplete.json
run_parse "Buy milk @movies/ " record-parse-movie-buy-milk-incomplete.json
run_parse "@movies/ " record-parse-movie-empty-incomplete.json
run_parse "Blaze @eat/" record-parse-blaze-incomplete.json
run_parse "The Little Mermaid @mo" record-parse-mermaid-mo.json

# Completion fixtures.
run_complete "$OPTIONAL_CARET" "$(cursor_of "$OPTIONAL_CARET")" record-complete-optional-caret.json
run_complete "@" "$(cursor_of "@")" record-complete-route.json
run_complete "Ramen Nagi @eat/
- " "$(cursor_of "Ramen Nagi @eat/
- ")" record-complete-field.json
run_complete "Ramen Nagi @eat/
- status:: " "$(cursor_of "Ramen Nagi @eat/
- status:: ")" record-complete-value-caret.json
run_complete "Ramen Nagi @eat/
- url:: " "$(cursor_of "Ramen Nagi @eat/
- url:: ")" record-complete-value-url.json -F url
run_complete "Ramen Nagi @eat/
- rating:: " "$(cursor_of "Ramen Nagi @eat/
- rating:: ")" record-complete-value-number.json -F rating
run_complete "Ramen Nagi @eat/
- occasion:: " "$(cursor_of "Ramen Nagi @eat/
- occasion:: ")" record-complete-value-text-plain.json -F occasion
run_complete "Ramen Nagi @eat/
- location:: NoMatchingTown" "$(cursor_of "Ramen Nagi @eat/
- location:: NoMatchingTown")" record-complete-value-suggest-nomatch.json
run_complete "Ramen Nagi @eat/" "$(cursor_of "Ramen Nagi @eat/")" record-complete-next-missing-first.json -n
run_complete "Ramen Nagi @eat/
- status:: liked" "$(cursor_of "Ramen Nagi @eat/
- status:: liked")" record-complete-next-missing-middle.json -n
run_complete "Ramen Nagi @eat/
- status:: liked
- category:: Ramen" "$(cursor_of "Ramen Nagi @eat/
- status:: liked
- category:: Ramen")" record-complete-next-missing-last.json -n
run_complete "Ramen Nagi @eat/" "$(cursor_of "Ramen Nagi @eat/")" record-complete-named-visited.json -F visited
run_complete "Ramen Nagi @eat/" "$(cursor_of "Ramen Nagi @eat/")" record-complete-named-status.json -F status
run_complete "Ramen Nagi @eat/" "$(cursor_of "Ramen Nagi @eat/")" record-complete-choice-flat.json -F status
run_complete "Ramen Nagi @eat/
- section:: " "$(cursor_of "Ramen Nagi @eat/
- section:: ")" record-complete-choice-outline-caret.json
run_complete "Ramen Nagi @eat/" "$(cursor_of "Ramen Nagi @eat/")" record-complete-choice-outline.json -F section
run_complete "Ramen Nagi @eat/" "$(cursor_of "Ramen Nagi @eat/")" record-complete-choice-mixed.json -F visibility
run_complete "Ramen Nagi @eat/
- section:: glo" "$(cursor_of "Ramen Nagi @eat/
- section:: glo")" record-complete-choice-outline-filtered.json
run_complete "@eat#" 5 record-complete-section-create.json
# Ordinary caret-at-create-route complete (no -n): record_target rows.
run_complete "Ramen Nagi @eat/" "$(cursor_of "Ramen Nagi @eat/")" record-complete-target-create.json
run_complete "@eat/" 5 record-complete-target-bare.json
# Seven or more category values from the extra restaurants.
run_complete "Ramen Nagi @eat/
- status:: liked
- category:: " "$(cursor_of "Ramen Nagi @eat/
- status:: liked
- category:: ")" record-complete-category-many.json
# Current-value named edit on a complete record.
run_complete "Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark" "$(cursor_of "Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark")" record-complete-named-status-current.json -F status
run_complete "The Little Mermaid @movies/ " "$(cursor_of "The Little Mermaid @movies/ ")" record-complete-movie-next-missing-first.json -n
run_complete "Buy milk @movies/ " "$(cursor_of "Buy milk @movies/ ")" record-complete-movie-buy-milk-next-missing-first.json -n
run_complete "@movies/ " "$(cursor_of "@movies/ ")" record-complete-movie-empty-next-missing-first.json -n
run_complete "Blaze @eat/" "$(cursor_of "Blaze @eat/")" record-complete-blaze-next-missing-first.json -n
run_rewrite "@eat/" 5 capture-rewrite-eat-bare.json

# Record-note +stem, #tag, and H2 section completion, plus the comma
# rewrite that arms record_ref restore. Exact +stem keeps the row with
# initial_selection none so Return can submit. Parent-task comma stays
# on a task draft so the Mac can prove restore does not leak.
RECORD_REF_PLUS="@eat/nagi
- note +"
RECORD_REF_EXACT="@eat/nagi
- note +ninja_sushi"
RECORD_REF_EMPTY="@eat/nagi
- note +zzzz"
RECORD_REF_BARE_EMPTY="@single/only
- note +"
RECORD_REF_BARE_COMMA="@single/only
- note ,"
RECORD_TAG="@eat/nagi
- note #hi"
RECORD_SECTION="@eat/nagi
- #Evi"
RECORD_COMMA="@eat/nagi
- note ,"
run_complete "$RECORD_REF_PLUS" "$(cursor_of "$RECORD_REF_PLUS")" \
  record-complete-record-ref.json
run_complete "$RECORD_REF_EXACT" "$(cursor_of "$RECORD_REF_EXACT")" \
  record-complete-record-ref-exact.json
run_complete "$RECORD_REF_EMPTY" "$(cursor_of "$RECORD_REF_EMPTY")" \
  record-complete-record-ref-empty.json
run_complete "$RECORD_REF_BARE_EMPTY" "$(cursor_of "$RECORD_REF_BARE_EMPTY")" \
  record-complete-record-ref-bare-empty.json
run_complete "$RECORD_TAG" "$(cursor_of "$RECORD_TAG")" \
  record-complete-record-tag.json
run_complete "$RECORD_SECTION" "$(cursor_of "$RECORD_SECTION")" \
  record-complete-record-section.json
run_rewrite "$RECORD_COMMA" "$(cursor_of "$RECORD_COMMA")" \
  capture-rewrite-record-ref-comma.json
run_rewrite "$RECORD_REF_BARE_COMMA" "$(cursor_of "$RECORD_REF_BARE_COMMA")" \
  capture-rewrite-record-ref-bare-comma.json
run_rewrite "@cash," "$(cursor_of "@cash,")" \
  capture-rewrite-parent-task-comma.json
run_parse "$RECORD_REF_EXACT" record-parse-record-ref.json
run_parse "$RECORD_REF_PLUS" record-parse-record-ref-empty.json
run_parse "$RECORD_REF_BARE_EMPTY" record-parse-record-ref-bare-empty.json
run_capture_dry "$RECORD_REF_EXACT" record-capture-record-ref-links.json
run_rewrite "$RECORD_REF_PLUS" "$(cursor_of "$RECORD_REF_PLUS")" \
  capture-rewrite-alias-tip-record-ref.json
RECORD_SECTION_HIDE="@eat/nagi
- #hi"
run_complete "$RECORD_SECTION_HIDE" "$(cursor_of "$RECORD_SECTION_HIDE")" \
  record-complete-record-section-hide.json

# Editor assists on create and update records. Keep each response truthful
# at its exact draft/caret, including the next keystroke and accepted note.
for action in create update; do
  if [[ "$action" == create ]]; then
    record_title="Ramen Nagi @eat/"
  else
    record_title="@eat/nagi"
  fi
  for stage in note note-filtered note-accepted task; do
    case "$stage" in
      note) token="[[d" ;;
      note-filtered) token="[[de" ;;
      note-accepted) token="[[dev]]" ;;
      task) token="((" ;;
    esac
    record_draft="$record_title
- See the $token"
    run_parse "$record_draft" "record-parse-$action-$stage.json"
    run_complete "$record_draft" "$(cursor_of "$record_draft")" \
      "record-complete-$action-$stage.json" --all-tasks
  done
done

# Capture fixtures (dry-run previews, one commit, and refusals). The
# commit runs last so its scratch-vault write cannot affect earlier
# fixtures; commit operations affect only the scratch vault.
RICH_RESTAURANT="Café \"Møø\": Ramen! @eat/
- status:: liked
- category:: Ramen
- location:: Clark: Downtown
- companions:: [[kelly|Kel]]
- visited:: 2026-10-29
- First visit was great.
  - Extra chili oil on the side.
- Second note."
run_capture_dry "$RICH_RESTAURANT" record-capture-restaurant.json
run_capture_dry "Talk Python @podcasts/
- status:: subscribed
- category:: Tech" record-capture-podcast.json
run_capture_dry "Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark

Talk Python @podcasts/
- status:: subscribed
- category:: Tech" record-capture-two-records.json
run_capture_dry "Fix parser @dev

Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark" record-capture-mixed.json
run_capture_refusal "Ramen Nagi @eat/
- status:: liked" record-capture-missing.json 2
run_capture_refusal "Ramen Nagi @eat/
- status:: nope
- category:: Ramen
- location:: Clark" record-capture-invalid.json 2
run_capture_refusal "Blaze @eat" record-capture-bare-album.json 2
run_capture_refusal "Blaze @eat/" record-capture-blaze-incomplete.json 2
run_capture_dry "Ramen Nagi @eat/
- status:: liked
- category:: Ramen
- location:: Clark
- companions::" record-capture-optional-empty.json
run_capture_dry "@eat/nagi
- Went back" record-capture-update.json
run_capture_commit "$RICH_RESTAURANT" record-capture-restaurant-commit.json

# Targets fixture (record rows with type/emoji/count).
run_targets record-targets.json

# Choice-rule and area fixtures from the rules vault (root album trail):
# a rule-filled parse (`source: rule` + `rule_by`), choice `rule_effects`,
# and `values: area` candidates (hue + breadcrumb detail).
RULE_FILLED="North Loop @trail/
- status:: liked"
run_parse_rules "$RULE_FILLED" record-parse-rule-filled.json
STATUS_CARET="North Loop @trail/
- status:: "
run_complete_rules "$STATUS_CARET" "$(cursor_of "$STATUS_CARET")" \
  record-complete-rule-effects.json
AREA_CARET="North Loop @trail/
- status:: liked
- area:: "
run_complete_rules "$AREA_CARET" "$(cursor_of "$AREA_CARET")" \
  record-complete-area.json
AREA_FILTERED="North Loop @trail/
- status:: liked
- area:: lov"
run_complete_rules "$AREA_FILTERED" "$(cursor_of "$AREA_FILTERED")" \
  record-complete-area-filtered.json

# Provenance README (not a test fixture).
cat > "$fixtures/record-fixtures-README.md" <<EOF
# Record fixtures

Generated from a real Bob; never hand-edit the JSON.

- bob: $bob_commit
- albums: eat (restaurant, 🍽️, owner body) + podcasts (podcast, 🎙️, owner dev) + movies (movie, 🎬, owner body) +
  single (item, owner body; one current record and no siblings),
  companions default [[kelly]]; eat also has described flat and depth-two choices,
  one deliberately undescribed field, one mixed described/undescribed choice field,
  bounded number and non-suggest text fields, and no config records: block
- vault: eat.md + podcasts.md + movies.md + single.md album notes, eat/nagi.md (with ## Evidence),
  eat/ramen_ya.md, eat/cafe_moo.md, eat/pizza_roma.md, eat/taco_luna.md,
  eat/thai_orchid.md, eat/burger_joint.md, eat/sushi_den.md, eat/ninja_sushi.md,
  podcasts/techmeme.md, single/only.md (the sole record in its album, so bare \`+\`
  truthfully has zero siblings); dev.md has ID-bearing Plan dinner and ID-less Book a
  table tasks
- rules vault: root.md + dev.md (parent root) + love.md (parent dev) areas and
  the trail root album (status choice rules, required values: area field)
- clock: $NOW, TZ=UTC0, isolated XDG dirs, scratch vault only
- command shapes: capture-parse (including field/value caret drafts,
  the choice-field caret,
  optional visited:: caret with all required fields set, also completed
  at the draft's end without -n or -F,
  existing-record @eat/nagi, title-first update with status:: liked,
  bare-album Blaze @eat refusal, title-less @eat/ record route, title-bearing
  movie incomplete "The Little Mermaid @movies/ " plus buy-milk/empty
  variants, Blaze @eat/ incomplete, and the "The Little Mermaid @mo"
  partial-route parse, plus create/update editor-assist drafts),
  capture-complete (caret, -n, -F, route, section, create-route
  record_target including title-less @eat/, 7+ category values,
  url/number/plain-text values and a no-match suggest value,
  described flat/nested/mixed choice values and a filtered nested breadcrumb,
  current-value named edit, movie next-missing (mermaid, buy-milk, empty)
  and Blaze next-missing); create/update note bullets with [[d, [[de,
  accepted [[dev]], and (( (with --all-tasks for Task Wikilink rows),
  capture-rewrite (title-less @eat/ stays
  literal; record-note comma on @eat/nagi note text is record_ref;
  @cash, stays parent_task),
  capture-complete record_ref (+, exact +ninja_sushi with
  initial_selection none, empty +zzzz, and bare + in single/only with no rows),
  matching bare-plus capture-parse and record_ref comma-rewrite fixtures,
  record_tag (- note #hi),
  record_section (- #Evi against the Evidence heading; - #hi hide
  utility in section context), capture-rewrite of the plus draft for
  the record_ref sigil_alias_tip phrase,
  capture-parse of the exact +ninja_sushi draft,
  capture --dry-run of that draft (links_copy),
  capture --dry-run (restaurant with choice glyphs, aliased link,
  Unicode/quotes/colons, nested notes; podcast with no notes; two
  records; mixed task/record; missing, invalid, bare-album, and Blaze
  incomplete refusals; explicit empty optional; existing-record note
  append), one capture commit, capture-targets,
  rules-vault rule-filled parse, choice rule_effects, and area candidates
  (bare and lov-filtered)

Regeneration also refreshes older fixtures to the current Bob output:
grammar 29, album-index previews, omitted empty Notes headings, the movies
route/target, and current category suggestion ordering. The scratch tasks
shift the mixed capture's task locator.

Older-Bob fixtures (no record keys) are checked in by hand:
record-parse-old-bob.json, record-complete-old-bob.json,
record-targets-old-bob.json.

record-complete-choice-old-bob.json preserves a pre-description \`record_value\`
response for tolerant decoding and the compact one-line Mac choice well.
EOF

echo "Generated record fixtures with $($bob_bin --version | head -n 1)"
