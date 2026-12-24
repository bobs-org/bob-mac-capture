---
title: "Tasks with TODOs"
description: "How the draft and the live preview mark a task's TODOs, and the question Mac Capture asks before it puts #agent on one."
---

# Tasks with TODOs

Mac Capture marks the [TODOs](https://bobs-org.github.io/task-todos/) a task still
has, and asks before it puts `#agent` on such a task. Bob finds the TODOs and writes
the question; the app only shows them.

## In the draft {#draft}

A TODO lights up as you type it. In `Ship 🚀 TODO: pick [[host]] %o:agent`, the colon
turns `TODO:` bold navy on gold and _pick_ warm italic, as in the
[agenda](idle-agenda.md#todos). The link and the tag keep their own colors. A
requirement that says only `TODO` lights up too, and goes plain again when you type
more. The text, the caret, the line height, and undo stay as they are.

A repaint waits while an input method composes a character or while text is selected,
and catches up when that ends. In a [recipe](sase-recipes.md), the language server
colors the text after a header, never the header.

## In the preview {#preview}

The preview marks the same TODOs on the exact lines Bob will file, and those already in
an existing task. Links, tags, code, and struck text keep their own look, and a changed
line keeps its green or blue wash. TODOs in a closed task are faded.

One gold pill such as `TODO 2` follows the task's title. It counts the whole block, so a
note added to an old task still shows every TODO there, folded or not. An open task
tagged `#agent` reads `⚠ TODO 2` with an orange ring. VoiceOver says `2 TODOs`, or
`#agent task with 2 TODOs`. A held preview keeps the marks and count it came with.

When a capture would put `#agent` on the task, a quiet banner leads the preview with
Bob's question, such as "Arm #agent with 2 TODOs?". Return keeps its color, and nothing
is asked yet.

## The card

Capturing opens a card with Bob's words, each task's TODOs, and what arming does.
Nothing has been written at this point.

| Key | What happens |
| --- | --- |
| `Y`, or the **Arm anyway** button | Captures once and leaves the TODOs in the task |
| Return, with or without modifiers | Points at `Y`; it never approves |
| Esc, `q`, Control-[, or **Keep untagged** | Closes the card and keeps the draft |

`Y` repeats the capture you submitted, with the same choices, clipboard, and open
or copy request. If the TODOs changed in the meantime, the card shows the new
list and asks again. Editing the draft or canceling drops your answer.

When a draft also closes an email task, the email card comes first and the TODO
card second.

## Protocol {#protocol}

| Bob reply | What the app does |
| --- | --- |
| `agent_todo` on a dry run | Shows the banner; its digest is never sent |
| `agent_todo_confirmation_required` | Opens the card |
| `agent_todo_confirmation_mismatch` | Shows the new report and waits for a new `Y` |
| Either code without a digest, title, and task to show | Keeps the draft and shows Bob's error |
| `todo_marks` on `capture-parse` | Marks the draft it read, byte for byte |
| `todo_marks` on `preview_rows` and on task card lines | Marks that line |
| `todo` beside them | Puts the pill after that task's title |
| `task_line_todo_marks` and `todo` on the item | Does both for a new project, which has no `preview_rows` |

`Y` resubmits once with `--agent-todos <digest>` from the refusal on screen. Bob
defines the [report and digest](https://bobs-org.github.io/task-todos/#confirm).

- The retry repeats the refused submission's arguments, including
  `--expect-clip-sha256` and past windows, even if the preview has refreshed.
- An approved `--mail-close` digest stays with the submission, so the TODO retry
  sends both. Email confirmations repeat their submission the same way.
- The button labels follow Bob's title, because the report has none.

An older Bob omits `agent_todo` and adds `#agent` without asking. One that omits the
marks and counts gets a plain draft and preview.
