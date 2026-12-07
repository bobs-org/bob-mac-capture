# Ref reparent contract fixtures

Every `refs-reparent-*.json` file except `partial` is real `bob ref reparent -o -f json`
output from bob-cli 0.7.0 (HEAD `e0af0904`), generated on 2026-12-07 against scratch
copies of bob-cli's `tests/fixtures/ref_tasks/vault` with `BOB_NOW=2026-10-06 12:00:00`.
No fixture came from the real vault. Only the absolute scratch-vault prefix was replaced
with `/vault` and the `recovery` directory with `/state/bob-cli/ref-reparent/fixture/0`.

- `preview`: dry run of a live reading task from area `sase` to project `bob`; one
  follow-up stays behind; Bob returns a reverse `undo.argv`.
- `archived-preview`: dry run of a closed archived task moving `done/sase_done.md` to
  `done/bob_done.md`.
- `frontmatter-preview`: dry run of a closed-v1 reference: only `parent:` changes, the
  PDF marker follows on the next scan, and there is no prior parent route to undo.
- `refusal`: exit 1 refusal of an open in-note v1 tracker (`open_v1_tracker`).
- `applied`: offline apply of `preview`, committed locally.
- `unchanged`: the same apply repeated: a no-op with `undo: null` and an `undo_hint`.
- `moved-back`: running the reverse move (to `sase`) after `applied`.
- `repaired`: same-parent apply on a fresh vault: Bob repairs the projection only.
- `partial`: hand-built from `applied` following bob-cli's `partial_apply` branch in
  `src/native/highlights_ref/reparent/mod.rs` (exit 1, `ok: false`, `applied: true`,
  committed applied paths, one deferred path).

`refs-catalog-reparent.json` is `bob __catalog --protocol 1` from the same build, trimmed
to the `ref-reparent` and `ref-scan` entries. `refs-catalog-no-reparent.json` removes the
`ref-reparent` entry to model a catalog-capable Bob that predates the command.

`fake-bob` serves `preview` for `ref reparent -d`, `applied` otherwise, and
`refs-catalog-reparent.json` for `__catalog`. `FAKE_BOB_REF_REPARENT_FIXTURE` and
`FAKE_BOB_REF_REPARENT_EXIT` override the reparent response (exit 2 emits no JSON to
model an older bob); `FAKE_BOB_CATALOG_FIXTURE`, `FAKE_BOB_CATALOG_EXIT`, and
`FAKE_BOB_CATALOG_UNSUPPORTED=1` (clap's unrecognized-subcommand failure) control the
catalog. The existing `FAKE_BOB_RECORD_PATH` records argv.
