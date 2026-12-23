---
title: "Mac Capture clips"
description: "When Bob Mac Capture reads the clipboard, how it shows saved clips and snippet text, and what an older Bob leaves out."
---

A clip is clipboard content that Bob files with a capture. `%c` uses the live clipboard,
and `%c:<name>` uses a [saved clip](https://bobs-org.github.io/capture/#saved-clips). Bob
owns the grammar, the clipboard read, and the files; the app shows what Bob returns. The
card's layout is in [Clip card](capture-previews.md#clip-card).

## When the clipboard is read

Bob reads the live clipboard for a preview only when `capture-parse` reports a clip with
`clip.source: "live"`. Every other preview passes `--no-clip`.

| Draft | Preview | Later copies |
| --- | --- | --- |
| `%c`, `%c3`, `%c!` | Reads the clipboard | Refresh the preview |
| Only saved clips | Passes `--no-clip`; Bob still loads the saved clips | Ignored |
| Saved and live clips | Reads the clipboard for the live clips | Refresh the live clips; the saved ones stay the same |
| `%c*` that was never expanded | Passes `--no-clip`; Bob refuses the draft | Ignored |

Submit sends the digest of the previewed clips, saved and live. If a live clip changed
since the preview, Bob refuses `clip_changed`, writes nothing, and the panel refreshes.

## Saved clips

A saved clip uses the Clip card with a pin glyph in place of the clipboard. Its header
starts with the time Bob saved it: `Pinned 2:02 PM · 1 image → under “Fix issue”`. A clip
from another day adds the date (`Pinned Dec 20, 2:02 PM`), and one from another year adds
the year. Several saved clipboard values read `3 clips` instead of `Last 3 clips`.

When an item has several clips and at least one is saved, each destination says which kind
it is: `Pinned 2:02 PM · 1 image → …` or `Live · 1 line → …`. The card keeps the clipboard
glyph unless every clip is saved. If Bob was told not to read the clipboard, a live clip
reads `Live · 1 clip not read → …` and the saved ones still show.

### If a saved clip can't be used

Bob refuses the draft with `clip_pin_unavailable` and writes nothing. The preview shows
Bob's reason and what to do, for example "Copy again and replace the pin with `%c*`". The
draft stays in the editor.

This can happen to a draft you stashed long ago. The
[stash](capture-panel.md#canceled-drafts) holds only the clip's name, and Bob keeps a saved
clip for at least 30 days after it was last saved. Restoring the draft always brings back
its text, even when the clip is gone.

## Snippet text

When Bob files text as a linked note, the card shows the note's path and the first lines of
its text, up to four. The font is monospaced, spaces are kept, and tabs align to eight
columns, so tables line up. A long line is cut off at the card's edge instead of wrapping.

The header counts the whole text (`Snippet · 42 lines`). When only part of it is shown,
`38 more lines` follows. VoiceOver reads the count, the shown lines, and how many more there
are.

Each history entry shows its own text. When several clips share a card, each note appears
once.

## Fields from Bob

| Field | Use | When absent |
| --- | --- | --- |
| Span `clip.source` (grammar 56): `live`, `pinned`, `pending` | Decides whether the clipboard is read and watched | Before grammar 56, any `%c` counts as live |
| `pinned` (`name`, `at`) | Pin glyph, saved time, and Pinned and Live labels | Clipboard header |
| `snippet_preview` (`lines`, `total_lines`) | Snippet text and the full line count | The note's path only; the header counts the link lines |

`pinned` and `snippet_preview` appear on `clip` and `clips[].clip`; history `entries[]`
have their own `snippet_preview`.
