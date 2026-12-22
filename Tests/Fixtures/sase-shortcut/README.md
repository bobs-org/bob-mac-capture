# SASE shortcut fixtures

Recorded with bob 0.10.0+150.gf79ac43 (bob-cli commit `f79ac433e02f89010c094011318ab17146de6d1b`, grammar 54).
`one-` files use an empty config. `two-` files use two synthetic machines.
Each draft keeps a note line after the caret, so every offset is an explicit
UTF-8 cursor in the middle of the text. Only the scratch root is normalized.

Set `BOB_BIN` to that executable and `BOB_CLI_DIR` to a checkout containing
its commit, then run `Scripts/generate-sase-block-fixtures.sh`. The script
stops if a reply differs from the three expansions or the refusals it names.
