# SASE recipe-line fixtures

Recorded with bob 0.10.0+unstamped (grammar 66).
`one-` files use an empty config. `two-` files use two synthetic machines
(`athena` default, `apollo`). Only the scratch root is normalized.

Set `BOB_BIN` to a grammar-66 `bob` executable and run
`Scripts/generate-sase-recipe-line-fixtures.sh`. The older grammar-53/54
fixtures in `sase-block/`, `sase-shortcut/`, and `sase-machine/` stay
untouched to prove compatibility with older Bob builds.
