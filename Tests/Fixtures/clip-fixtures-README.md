# Clip modifier fixtures

Regenerate with:

```bash
BOB_BIN=/path/to/bob BOB_CLI_DIR=/path/to/bob-cli Scripts/generate-clip-fixtures.sh
```

Generated from bob-cli commit `2d85cd4d73eb2284487dbf618b6fe1da62197710` (grammar 57).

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
