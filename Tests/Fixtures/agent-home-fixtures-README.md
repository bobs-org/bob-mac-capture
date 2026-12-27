# Agent home fixtures

`agent-home-replies.json` holds real Bob replies from
`Scripts/generate-agent-home-fixtures.sh`, run with bob-cli commit `ecb4316d5`. To
refresh it:

```bash
BOB_BIN=/path/to/bob Scripts/generate-agent-home-fixtures.sh
```

- vault: `dev.md` and `books.md` (areas), `sase.md` and its child `sase_bob.md`
  (projects), and `mac_inbox.md`, all in a scratch directory
- today: eleven links under READ, an empty FIX, and `plan.max_links: 13`
- clock: 2026-12-27 09:30:00, TZ=UTC0; the config names no agent variables

| Key | Replies |
| --- | --- |
| `parse`, `preview` | `capture-parse` and `capture --dry-run`, by draft |
| `complete` | `capture-complete` with the caret after `^`, by draft |
| `write` | a real `capture`, by draft: two that Bob files and two it refuses |
| `named` | `capture-targets`, and the inbox task: asked, kept (refused), and moved |

Replies are keyed by the exact draft, so a test finds one only when the app builds the
draft that Bob was asked about. fake-bob replays them with `FAKE_BOB_AGENT_HOME=1`.
