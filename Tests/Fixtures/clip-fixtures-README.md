# Clip modifier fixtures

Regenerate with:

```bash
BOB_BIN=/path/to/bob BOB_CLI_DIR=/path/to/bob-cli Scripts/generate-clip-fixtures.sh
```

Generated from bob-cli commit `1870c874791e10c481e158b65fbe8a538b08b4cc` (grammar 57).

- Bob's replies are stored unchanged. Every capture is a dry run over a scratch
  vault, with the clock at 2026-10-30 14:15:00 and `TZ=UTC0`.
- The clipboard is mocked, so the real pasteboard is never read. `-` means the
  command does not read it.
- Saved clips come from `bob capture-rewrite --expand-clip` and are dated
  2026-10-30 14:02:00 UTC. The image's source,
  `/tmp/bob-mac-capture-clip-fixture/clipboard/shot.png`, exists only while the script runs.
- `%c:image-7f3a9c124028b51e` was never saved.

| Fixture | Command | Draft | Clipboard |
| --- | --- | --- | --- |
| `clip-pin-parse-live.json` | `capture-parse` | `Fix issue %c` | - |
| `clip-pin-parse-live-file.json` | `capture-parse` | `Fix issue %c3!` | - |
| `clip-pin-parse-pinned.json` | `capture-parse` | `Fix issue %c:image-04de5360f61f4f82` | - |
| `clip-pin-parse-pinned-file.json` | `capture-parse` | `Fix issue %c:text-8863293ee8936aa2!` | - |
| `clip-pin-parse-mixed.json` | `capture-parse` | `Fix issue %c:image-04de5360f61f4f82\n- detail %c` | - |
| `clip-pin-parse-pending.json` | `capture-parse` | `Fix issue %c*` | - |
| `clip-pin-parse-malformed.json` | `capture-parse` | `Fix issue %c0` | - |
| `clip-pin-parse-missing.json` | `capture-parse` | `Fix issue %c:image-7f3a9c124028b51e` | - |
| `clip-pin-capture-image.json` | `capture --dry-run --no-clip` | `Fix issue %c:image-04de5360f61f4f82` | - |
| `clip-pin-capture-file.json` | `capture --dry-run --no-clip` | `Fix issue %c:text-8863293ee8936aa2!` | - |
| `clip-pin-capture-history.json` | `capture --dry-run --no-clip` | `Fix issue %c:clips-6b81c3b34393bc3a` | - |
| `clip-pin-capture-two.json` | `capture --dry-run --no-clip` | `Fix issue %c:image-04de5360f61f4f82\n- detail %c:text-8863293ee8936aa2!` | - |
| `clip-pin-capture-missing.json` | `capture --dry-run --no-clip` | `Fix issue %c:image-7f3a9c124028b51e` | - |
| `clip-pin-capture-mixed.json` | `capture --dry-run` | `Fix issue %c:image-04de5360f61f4f82\n- detail %c` | `hello-clip` |
| `clip-pin-capture-mixed-not-read.json` | `capture --dry-run --no-clip` | `Fix issue %c:image-04de5360f61f4f82\n- detail %c` | - |
| `clip-pin-capture-mixed-moved.json` | `capture --dry-run` | `Fix issue %c:image-04de5360f61f4f82\n- detail %c` | `copied later` |
| `clip-pin-capture-mixed-changed.json` | `capture --dry-run --expect-clip-sha256 fca70edbaa5bef72a2c34655f3f659a6383fa7a4c27e2b04691795c7f149b77a` | `Fix issue %c:image-04de5360f61f4f82\n- detail %c` | `copied later` |
| `clip-file-capture-short.json` | `capture --dry-run` | `Fix issue %c!` | a two-line trace |
| `clip-file-capture-sites.json` | `capture --dry-run` | `Fix issue %c!\n- detail %c!` | a two-line trace |
| `clip-file-capture-long.json` | `capture --dry-run` | `Fix issue %c!` | a 42-line table |
| `clip-file-capture-history.json` | `capture --dry-run` | `Fix issue %c2!` | a two-line trace, then a 42-line table |
| `clip-expand-bullets.json` | `capture-rewrite --expand-clip` | `Fix issue %c*\|` | two plain lines |
| `clip-expand-children.json` | `capture-rewrite --expand-clip` | `Fix issue %c*\|\n- check CI\n  - twice` | two plain lines |
| `clip-expand-unicode.json` | `capture-rewrite --expand-clip` | `Fix é🧪 %c*\|\n- détail` | two plain lines |
| `clip-expand-crlf.json` | `capture-rewrite --expand-clip` | `Fix issue %c*\|\r\n- check CI` | two plain lines |
| `clip-expand-slot.json` | `capture-rewrite --expand-clip` | `Fix issue\n- %c*\|\n- after` | two plain lines |
| `clip-expand-file.json` | `capture-rewrite --expand-clip` | `Fix issue %c!*\|` | two plain lines |
| `clip-expand-literal.json` | `capture-rewrite --expand-clip` | `Fix a %c*\| more words` | two plain lines |
| `clip-expand-refused.json` | `capture-rewrite --expand-clip` | `Fix %c %c*\|` | two plain lines |
| `clip-expand-image.json` | `capture-rewrite --expand-clip` | `Fix shot %c*\|` | the path of `shot.png` |
| `clip-expand-history.json` | `capture-rewrite --expand-clip` | `Fix issue %c3*\|` | three texts |
| `clip-expand-empty.json` | `capture-rewrite --expand-clip` | `Fix nothing %c*\|` | nothing |
| `clip-expand-menu.json` | `capture-complete` | `Fix issue %c` | - |
| `clip-expand-menu-star.json` | `capture-complete` | `Fix issue %c*` | - |
| `clip-expand-parse-bullets.json` | `capture-parse` | `Fix issue\n- assertion failed: left == right\n- at tests/cli/capture/clip.rs:88` | - |
