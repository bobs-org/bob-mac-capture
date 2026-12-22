# SASE block fixtures

Recorded with bob 0.10.0+130.g08889b4 (bob-cli commit `08889b4e579d5be3cab481d7c4c92e5c559d06b5`, grammar 53).
`parse.json` is the byte-for-byte upstream `tests/fixtures/capture_sase/parse.json`
at that commit. The other parses include the full Bob response. Preview files
are dry runs for the matching parse inputs. Only the scratch root is normalized.

Set `BOB_BIN` to that executable and `BOB_CLI_DIR` to a checkout containing
its commit, then run `Scripts/generate-sase-block-fixtures.sh`. The script
creates a scratch vault with a synthetic work note, a fixed clock and empty
config. The invalid target has two direct recipe fences.

`rewrite-expand.json` is Bob's `%sa` insertion, and `complete-agent.json` is
the CAPTURE AS menu after `%o:agent` on a plus target. `parse-directive-menu.json`
is the parse of that same trailing `%`. The screenshot parse fixtures carry the
directive marker and recipe payload spans used by the Mac editor presentation tests.
