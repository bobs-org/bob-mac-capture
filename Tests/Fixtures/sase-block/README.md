# SASE block fixtures

Recorded with bob 0.10.0+110.g3cdda7c (bob-cli commit `3cdda7cd4be99459cdd97fa642f52d5ada417867`, grammar 52).
`parse.json` is the byte-for-byte upstream `tests/fixtures/capture_sase/parse.json`
at that commit. The other parses include the full Bob response. Preview files
are dry runs for the matching parse inputs. Only the scratch root is normalized.

Set `BOB_BIN` to that executable and `BOB_CLI_DIR` to a checkout containing
its commit, then run `Scripts/generate-sase-block-fixtures.sh`. The script
creates a scratch vault with a synthetic work note, a fixed clock and empty
config. The invalid target has two direct recipe fences.

`rewrite-expand.json` is Bob's `%sa` insertion, and `complete-agent.json` is
the CAPTURE AS menu after `%o:agent` on a plus target. The screenshot parse
fixtures carry the directive marker and recipe payload spans used by the Mac
editor presentation tests.
