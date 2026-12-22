# SASE machine fixtures

Recorded with bob 0.10.0+145.gf466f6f (bob-cli commit `f466f6f7c65ebf1308b1077c20825c379abed1ad`, grammar 54) and two
configured machines: `athena` (the default) and `apollo`. Each file is one
complete Bob reply; only the scratch root is normalized.

Set `BOB_BIN` to that executable and `BOB_CLI_DIR` to a checkout containing
its commit, then run `Scripts/generate-sase-machine-fixtures.sh`. The script
creates a scratch vault with a synthetic work note, a fixed clock, and its own
config. In that note `plain` has no recipe, `routed` stores one on
`apollo`, and `bare` names `apollo` with no recipe.

`fake-bob` replays these files for the same drafts when
`FAKE_BOB_SASE_MACHINES` is set. `sase-block/` stays at grammar 53 as the
older-Bob evidence.
