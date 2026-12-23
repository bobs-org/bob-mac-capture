---
title: "Copy task text"
description: "Control-Shift-Return, Bob's copy-text capability, and clipboard history behavior in Mac Capture."
---

# Copy task text

Press **Control-Shift-Return** to capture and copy the task text Bob renders
from the configured capture template.

## Keyboard behavior

| Surface | Control-Shift-Return |
| --- | --- |
| Editor | Capture and copy; an active type-expansion lead or grace period keeps its Return behavior |
| Completion | Accept the selected row, then capture and copy; without a selection, submit the draft as typed |
| Capture picker | Accept the selected row, then capture and copy; without a selection, submit as typed |
| Move, Mail Close, Successor, or Inbox routing card | Confirm the staged choice and carry the copy action through capture |
| Go To (Tasks and Notes), record card, Add block ID, Name Pomodoro | Consume the chord; these surfaces do not capture |

Command-Return and Control-Return keep their existing open-notes behavior. Copy
and open are mutually exclusive. Command-Shift-Return no longer copies; the
capture panel ignores it.

## Bob capability

Mac Capture sends `bob capture --format json --copy-text` only after a successful
preview or capture from the same executable advertises `copy_text.supported: true`.
The app remembers that proof per executable. Without proof, the panel shows
**Update bob to copy task text with ⌃⇧↩**, retains the draft, and sends no
capture request with the unsupported option.

Bob returns the exact strings to copy:

```json
{
  "copy_text": {
    "supported": true,
    "template": "the ^{block_id} task in the {path} file",
    "texts": [
      {
        "item": 0,
        "text": "the ^task-id task in the ~/bob/day.md file",
        "relative_path": "day.md",
        "block_id": "task-id"
      }
    ]
  }
}
```

Each `texts[]` entry is associated with its originating `captures[]` item by
`item`. Mac Capture copies `text` as returned; it does not reconstruct paths,
block IDs, or template output. Older Bob versions omit `copy_text`; ordinary
captures continue to work.

## Clipboard history

One returned string is copied immediately. For multiple strings, the newest
task is copied first, followed by earlier tasks about one second apart. This
leaves the first task from the draft on the live clipboard after the sequence
finishes. A user clipboard change or a newer copy request cancels remaining
writes. Mac Capture watches the pasteboard change counter for cancellation and
does not read clipboard content for this feature.

The status says `Copied <text>` for one task, `Copied N task texts` for several,
or `Captured, but nothing was copied` when Bob returns no task text. The
notification reports the same result.
