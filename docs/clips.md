---
title: "Mac Capture clips"
description: "When Bob Mac Capture reads the clipboard, how `%c*` expands while you type, how saved clips look, and what an older Bob leaves out."
---

A clip is clipboard content that Bob files with a capture. `%c` uses the live clipboard,
`%c*` [reads it while you type](#expand-a-clip-while-you-type), and `%c:<name>` uses a
[saved clip](https://bobs-org.github.io/capture/#saved-clips). Bob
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

## Expand a clip while you type

Type the `*` that finishes `%c*`, `%c3*`, `%c!*`, or `%c3!*`, or pick **Expand now** from
the `%` menu. Bob reads the clipboard once and puts the result in the draft: bullets for
short plain text, otherwise a `%c:<name>` token for a [saved clip](#saved-clips).
[Expand a clip while you type](https://bobs-org.github.io/capture/#expand-a-clip-while-you-type)
says which you get.

- The star works where `%c` does: at either end of a line, beside any other markers. In
  the middle of a sentence it is ordinary text.
- Only a key press or the menu row reads the clipboard. Pasting, input methods, undo, redo,
  and restoring a draft leave `%c*` as text.
- The last good preview stays until the new one is ready. After 150 ms the status line
  reads **Reading clipboard…**, and VoiceOver then hears Bob's result, such as "Added 2
  bullets from the clipboard".
- Command-Z puts back the star and the caret. To expand it again, retype the star or pick
  **Expand now**.

You can keep typing while Bob reads. The panel holds your keys for up to two seconds and
types them after the clip, in order. A Return you press early captures only if the clip
expanded.

### If the star stays

The draft and the keys you typed stay as they are, and any Return you pressed is dropped.

| Status line | What to do |
| --- | --- |
| Bob's own reason, such as "Clipboard empty. Copy text and retype the star." | Follow it |
| The clipboard changed while Bob read it | Retype the star to use the new copy |
| Bob took too long to read the clipboard, or could not expand the clip | Retype the star |
| This bob cannot expand clips in the draft · update bob | Upgrade `bob` to grammar 57 or later |

Switching apps, closing the panel, or moving to another field while Bob reads also leaves
the star. A late answer never changes the draft.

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
| `capture-rewrite --cursor BYTE --expand-clip` (grammar 57): `edits`, `cursor`, `summary`, `notices` | Expands `%c*` with one edit | The star stays, with an update hint |
| Completion `continuation.rewrite` | **Expand now** runs the expansion after inserting `%c*` | Older Bob has no such row |
| `pinned` (`name`, `at`) | Pin glyph, saved time, and Pinned and Live labels | Clipboard header |
| `snippet_preview` (`lines`, `total_lines`) | Snippet text and the full line count | The note's path only; the header counts the link lines |

`pinned` and `snippet_preview` appear on `clip` and `clips[].clip`; history `entries[]`
have their own `snippet_preview`.
