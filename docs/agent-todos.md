---
title: "Tasks with TODOs"
description: "The question Mac Capture asks before it puts #agent on a task that still has TODOs."
---

# Tasks with TODOs

Mac Capture asks before it puts `#agent` on a task that still has
[TODOs](https://bobs-org.github.io/task-todos/). Bob finds the TODOs and writes
the question; the app only shows it.

## In the preview

The preview leads with a quiet banner that carries Bob's question, such as "Arm
#agent with 2 TODOs?". Return keeps its color, and nothing is asked yet.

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

`Y` resubmits once with `--agent-todos <digest>` from the refusal on screen. Bob
defines the [report and digest](https://bobs-org.github.io/task-todos/#confirm).

- The retry repeats the refused submission's arguments, including
  `--expect-clip-sha256` and past windows, even if the preview has refreshed.
- An approved `--mail-close` digest stays with the submission, so the TODO retry
  sends both. Email confirmations repeat their submission the same way.
- The button labels follow Bob's title, because the report has none.

An older Bob omits `agent_todo` and adds `#agent` without asking.
