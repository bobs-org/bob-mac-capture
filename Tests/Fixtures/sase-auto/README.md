# `%sase:auto` fixtures

Recorded with bob 0.11.0+gbe56bf2 (bob-cli commit `be56bf2f393db4e134756d0c4663ad0322e6c5d3`, grammar 69) and capacity
pacing on. `athena` is the default and has 7 of 32 units free. `apollo` has 8 of
20, so Bob picks it. `hypnos` is free but excluded. Each file is one complete
Bob reply; only the scratch root is normalized.

Set `BOB_BIN` to that executable and `BOB_CLI_DIR` to a checkout containing
its commit, then run `Scripts/generate-sase-auto-fixtures.sh`. It makes a
scratch vault, config, clock, and capacity cache, and never uses the network. In
the work note `plain` has no recipe and `routed` stores one on `athena`.

`index.tsv` maps each command, cursor, and draft to its file. `fake-bob` reads
it when `FAKE_BOB_SASE_AUTO` is set.
