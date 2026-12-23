#!/usr/bin/env bash
# Generate truthful snippet authoring fixtures from a landed snipstop.
# Follows Scripts/generate-task-tag-fixtures.sh conventions: throwaway home,
# explicit SNIPSTOP_BIN (never PATH snipstop), documented inputs.
#
# Inputs:
#   SNIPSTOP_BIN: a built snipstop whose export reports `"authoring": 1`.
#   CHEZMOI_BIN: a real chezmoi. Defaults to the one on PATH.
#   SNIPSTOP_COMMIT: the commit SNIPSTOP_BIN was built from, for the README.
#
# Everything runs in a throwaway home: its own catalog, chezmoi source, and Git
# repository with a local bare remote. Nothing reads or writes the real catalog,
# and nothing reaches the network. Dry runs name a GitHub remote only so that
# `destination` reads as it does for real; a dry run never contacts it, and SSH
# is replaced with a command that fails.
#
# `chezmoi_missing` needs a host with no chezmoi in /opt/homebrew/bin or
# /usr/local/bin, because snipstop looks there itself. Run this on Linux.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
snipstop_bin="${SNIPSTOP_BIN:-}"
if [[ -z "$snipstop_bin" || ! -x "$snipstop_bin" ]]; then
  echo "Set SNIPSTOP_BIN to a built snipstop binary." >&2
  exit 1
fi
chezmoi_bin="${CHEZMOI_BIN:-$(command -v chezmoi || true)}"
if [[ -z "$chezmoi_bin" || ! -x "$chezmoi_bin" ]]; then
  echo "Set CHEZMOI_BIN to a chezmoi binary." >&2
  exit 1
fi

scratch_root="$(mktemp -d /tmp/bob-mac-capture-snippet-authoring-fixture.XXXXXX)"
trap 'chmod -R u+w "$scratch_root"; rm -rf -- "$scratch_root"' EXIT
stable_root="/tmp/bob-mac-capture-snippet-authoring-fixture"
fixtures="$repo_root/Tests/Fixtures/snippet-authoring"
home="$scratch_root/home"
repo="$home/.local/share/chezmoi"
source_file="$repo/home/dot_config/snipstop/snippets.yml"
deployed="$home/.config/snipstop/snippets.yml"
bare="$scratch_root/dotfiles.git"
github="git@github.com:someone/dotfiles.git"
mkdir -p "$fixtures" "$home/bin" "$home/.config/snipstop" "$(dirname "$source_file")"
ln -s "$(readlink -f "$chezmoi_bin")" "$home/bin/chezmoi"

run() {
  env -i HOME="$home" PATH="$home/bin:/usr/bin:/bin" LANG=C.UTF-8 TZ=UTC0 \
    GIT_SSH_COMMAND=false \
    GIT_AUTHOR_DATE="2026-12-22T12:00:00Z" GIT_COMMITTER_DATE="2026-12-22T12:00:00Z" \
    "$@"
}

git_repo() {
  run git -C "$repo" "$@"
}

persist() {
  python3 - "$1" "$fixtures/$2.json" "$scratch_root" "$stable_root" <<'PY'
import json
import pathlib
import re
import sys

source, destination, scratch_root, stable_root = sys.argv[1:]
raw = pathlib.Path(source).read_text()
for prefix in ("/private" + scratch_root, scratch_root):
    raw = raw.replace(prefix, stable_root)
# chezmoi names its temporary file at random.
raw = re.sub(r"(/\.snippets\.yml)\d+", r"\g<1>0", raw)
json.loads(raw)
pathlib.Path(destination).write_text(raw)
PY
}

# record NAME EXIT KIND TEXT ARGS...: run snipstop with TEXT on stdin, and stop if its
# exit status or `error.kind` is not the one this fixture is meant to show. KIND is
# "-" for a reply without an error.
record() {
  local name="$1" expected_exit="$2" expected_kind="$3" text="$4"
  shift 4
  local status=0 kind
  printf '%s' "$text" | run "$snipstop_bin" "$@" > "$scratch_root/raw.json" || status=$?
  kind="$(python3 -c 'import json, sys
print((json.load(open(sys.argv[1])).get("error") or {}).get("kind", "-"))' "$scratch_root/raw.json")"
  if [[ "$status" != "$expected_exit" || "$kind" != "$expected_kind" ]]; then
    echo "$name: expected exit $expected_exit and $expected_kind, got $status and $kind" >&2
    cat "$scratch_root/raw.json" >&2
    exit 1
  fi
  persist "$scratch_root/raw.json" "$name"
}

check() {
  local name="$1" exit="$2" kind="$3" scope="$4" trigger="$5" text="$6"
  record "$name" "$exit" "$kind" "$text" \
    add --json --scope "$scope" --dry-run -- "$trigger" -
}

save() {
  local name="$1" exit="$2" kind="$3" scope="$4" trigger="$5" text="$6"
  record "$name" "$exit" "$kind" "$text" add --json --scope "$scope" -- "$trigger" -
}

edit() {
  local name="$1" exit="$2" kind="$3" trigger="$4" text="$5"
  shift 5
  record "$name" "$exit" "$kind" "$text" \
    edit --json --scope global --body - "$@" -- "$trigger"
}

publish() {
  local name="$1" exit="$2" kind="$3"
  shift 3
  record "$name" "$exit" "$kind" "" publish --json "$@"
}

commit_all() {
  git_repo add -A
  git_repo commit --quiet -m "$1"
}

cat > "$home/.gitconfig" <<'INI'
[user]
  name = Fixture
  email = fixture@example.com
[init]
  defaultBranch = master
INI
echo home > "$repo/.chezmoiroot"
cat > "$source_file" <<'YAML'
version: 1
settings:
  capitalize_aliases: true
  chezmoi: true
snippets:
  Bar: "bar"
  cb: "one\ntwo"
  cout: "the command output below"
  fu: "follow up"
  q: { body: "%q:", direct_tab: true, description: "Quote" }
scopes:
  sase:
    bd: "the #{project} bead"
YAML
run git init --quiet --bare "$bare"
git_repo init --quiet
git_repo remote add origin "$bare"
commit_all "chore: Start"
git_repo push --quiet --set-upstream origin master
run "$home/bin/chezmoi" apply --force "$deployed"

# --- Plain text to a template.
record escape-money 0 - 'pay $10' escape --json -
record escape-call 1 literal_call 'then #[fu] now' escape --json -
record escape-variable 1 literal_variable 'the #{project} plan' escape --json -

# --- Checks. None of these writes.
check check-ready 0 - global cpan 'the capture panel'
check check-fields 0 - global ctx 'see $1 for ${2:context}'
check check-escaped 0 - global price 'pay \$10'
check check-taken 1 already_exists global cout 'text'
check check-taken-quote 1 already_exists global q 'text'
check check-taken-empty-text 1 empty_body global cout ''
check check-alias 1 alias_conflict global Fu 'text'
check check-capital 1 alias_conflict global bar 'text'
check check-other-scope 0 - global bd 'bead'
check check-other-scope-sase 0 - sase cout 'text'
check check-needs-variable 1 needs_variable global plan 'the #{project} plan'
check check-variable-sase 0 - sase plan 'the #{project} plan'
check check-scope-violation 1 validation global beads 'see #[bd]'
check check-cycle 1 validation global loop '#[loop]'
check check-missing-target 0 - global miss 'then #[nope]'
check check-one-letter 0 - global z 'text'
check check-multiline 0 - global two $'one\ntwo'
check check-identical 0 - global cout 'the command output below'
edit check-edit 0 - q '%quote' --dry-run
edit check-edit-not-found 2 not_found zz 'text' --dry-run

# --- Saves, and both exports as they are right before and right after the first one.
exports() {
  record "export-capture-$1" 0 - '' export --profile capture --format json --offsets utf16
  record "export-sase-$1" 0 - '' export --scope sase --format json --offsets utf16
}
exports before-add
save save-add 0 - global cpan 'the capture panel'
exports after-add
save save-unchanged 0 - global cpan 'the capture panel'
save save-raced 1 already_exists global cout 'text'
edit save-edit 0 - q '%quote'
edit save-edit-conflict 3 conflict q '%other' --expected-digest 0000

# --- Publishing. Dry runs name a GitHub remote; real runs push to the local one.
publish publish-other-edits 1 - --expect=cpan
git_repo remote set-url origin "$github"
publish publish-dry-run-edits 0 - --dry-run
git_repo remote set-url origin "$bare"
publish publish-pushed 0 - --expect=cpan --expect=q
git_repo remote set-url origin "$github"
publish publish-dry-run-clean 0 - --dry-run
git_repo remote set-url origin "$bare"
save save-sase 0 - sase plan 'the #{project} plan'
publish publish-no-push 0 - --expect=plan --no-push
echo "one" > "$repo/home/dot_bashrc"
commit_all "feat: Something else"
git_repo remote set-url origin "$github"
publish publish-dry-run-other-commits 1 - --dry-run
git_repo remote set-url origin "$bare"
publish publish-other-commits 1 - --expect=plan
publish publish-all 0 - --all
save save-for-unreachable 0 - global far 'far away'
mv "$bare" "$bare.away"
publish publish-unreachable 1 - --expect=far
mv "$bare.away" "$bare"
rm "$fixtures/save-for-unreachable.json"

# --- Saves that chezmoi stops.
cp "$deployed" "$scratch_root/deployed.yml"
echo "# by hand" >> "$deployed"
save save-target-edited 2 target_edited global late 'text'
cp "$scratch_root/deployed.yml" "$deployed"
rm "$home/bin/chezmoi"
save save-chezmoi-missing 2 chezmoi_missing global late 'text'
ln -s "$(readlink -f "$chezmoi_bin")" "$home/bin/chezmoi"
chmod 555 "$(dirname "$deployed")"
save save-apply-failed 2 apply_failed global late 'text'
check check-half-saved 0 - global late 'text'
chmod 755 "$(dirname "$deployed")"
save save-finished 0 - global late 'text'

# --- A catalog that cannot be read, and one that is not in a repository.
printf 'version: 1\nsnippets: [\n' > "$source_file"
check check-unreadable 2 io global cpan 'text'
plain="$scratch_root/plain"
mkdir -p "$plain"
printf 'version: 1\nsnippets:\n  fe: "for example"\n' > "$plain/snippets.yml"
publish publish-not-in-repo 2 not_in_repo --dry-run --config "$plain/snippets.yml"

snipstop_version="$(run "$snipstop_bin" --version)"
chezmoi_version="$(run "$home/bin/chezmoi" --version | sed -E 's/^chezmoi version (v[0-9.]+).*/\1/')"
cat > "$fixtures/README.md" <<MD
# Snippet authoring fixtures

Generated by \`Scripts/generate-snippet-authoring-fixtures.sh\` from
\`$snipstop_version\` (commit \`${SNIPSTOP_COMMIT:-unknown}\`) and chezmoi \`$chezmoi_version\`,
in a throwaway home with a local bare remote. The script lists the exact text
and trigger behind each file, and stops if snipstop answers with another exit
status or \`error.kind\`.

The catalog starts with global \`Bar\`, \`cb\` (two lines), \`cout\`, \`fu\`, and \`q\`
(\`direct_tab\`, with a description), and with \`bd\` for SASE recipes.

| Files | From |
| --- | --- |
| \`escape-*\` | \`snipstop escape -\` |
| \`check-*\` | \`snipstop add --dry-run\`, or \`edit --body - --dry-run\` for \`check-edit*\` |
| \`save-*\` | \`snipstop add\`, or \`edit --body -\` for \`save-edit*\` |
| \`export-*\` | The two exports Bob Mac Capture loads, right before and after \`save-add\` |
| \`publish-*\` | \`snipstop publish\` |

\`export-*-after-add\` carry the \`revision\` that proves \`save-add\` is live.
\`check-half-saved\` and \`save-finished\` follow \`save-apply-failed\`: the source
holds the snippet, and running the same command again deploys it.
MD
